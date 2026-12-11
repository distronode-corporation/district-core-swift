// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictAuthCore
import Foundation
import XCTest

/// A sign-out while the live session is a rescued successor (#97).
///
/// ⛔ THE STATE UNDER TEST: a rotation whose store write refused leaves the
/// live successor only in ``TokenRefreshCoordinator``'s rescue slot, and the
/// store holding the SPENT predecessor. A sign-out there used to revoke the
/// spent copy and then drop the live one, leaving a credential the server
/// honours with nothing on the device able to present, revoke or drain it.
final class SignOutRescueTests: XCTestCase {
    private struct Rig {
        let store: SpyTokenStore
        let refresh: TokenRefreshCoordinator
        let signOut: SignOutCoordinator
    }

    /// A signed-in device whose first refresh rotated `refresh-1` to
    /// `refresh-2` and whose store refused the successor, so `refresh-2` lives
    /// only in the rescue slot.
    private func rescued(
        revoke: some RevokeClient,
        coordinatorRevokes: Bool = true
    ) async -> Rig {
        let store = SpyTokenStore(session: AuthFixtures.session())
        let refresh = TokenRefreshCoordinator(
            store: store,
            refreshClient: ScriptedRefreshClient(script: [.success(AuthFixtures.tokens(index: 2))]),
            revokeClient: coordinatorRevokes ? revoke : nil,
            now: { AuthFixtures.now }
        )
        await store.failNextWrites(1)
        await expectEqual(.available("access-2")) { await refresh.accessToken() }
        // The precondition: the rescue is live and the disk copy is the spent one.
        await expectEqual("refresh-2") { await refresh.unpersistedSession?.refreshToken }
        await expectEqual("refresh-1") { await store.session?.refreshToken }
        let signOut = SignOutCoordinator(coordinator: refresh, store: store, revokeClient: revoke)
        return Rig(store: store, refresh: refresh, signOut: signOut)
    }

    /// ⛔ THE LIVE SUCCESSOR IS REVOKED, AND THE SPENT PREDECESSOR IS NOT SENT.
    func testASignOutRevokesTheRescuedSuccessorNotTheSpentDiskCopy() async {
        let client = ScriptedRevokeClient(script: [.accepted])
        let rig = await rescued(revoke: client)

        await rig.signOut.signOut()

        await expectEqual(["refresh-2"]) { await client.presented }
        await expectNil { await rig.store.revokePending }
        await expectNil { await rig.store.session }
        await expectNil { await rig.refresh.unpersistedSession }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await rig.refresh.accessToken() }
    }

    /// ⛔ THE OUTBOX ENTRY IS DURABLE BEFORE THE WIPE, as for a stored session,
    /// so a process death between the two still leaves the successor tracked.
    func testTheRescueIsRecordedInTheOutboxBeforeTheWipe() async {
        let client = ScriptedRevokeClient(script: [.accepted])
        let rig = await rescued(revoke: client)
        let before = await rig.store.operations.count

        await rig.signOut.signOut()

        let all = await rig.store.operations
        let operations = Array(all.dropFirst(before))
        let mark = operations.firstIndex(of: .markRevokePending)
        let wipe = operations.firstIndex(of: .clear)
        XCTAssertNotNil(mark, "the rescue was never recorded: \(operations)")
        XCTAssertNotNil(wipe, "the store was never wiped: \(operations)")
        if let mark, let wipe {
            XCTAssertLessThan(mark, wipe, "the wipe ran before the outbox write: \(operations)")
        }
        // ⚠️ The spent predecessor is never even read for the revoke.
        XCTAssertFalse(operations.contains(.read), "the stored copy was read for a revoke: \(operations)")
    }

    /// ⛔ A 503 KEEPS THE RESCUE IN THE OUTBOX AND STILL SIGNS OUT, and the
    /// launch drain presents it.
    func testADeferredRevokeOfTheRescueIsDrainedLater() async {
        let client = ScriptedRevokeClient(script: [.deferred(.serverUnavailable), .accepted])
        let rig = await rescued(revoke: client)

        await rig.signOut.signOut()

        await expectEqual("refresh-2") { await rig.store.revokePending }
        await expectNil { await rig.store.session }

        await rig.signOut.drainPendingRevoke()

        await expectEqual(["refresh-2", "refresh-2"]) { await client.presented }
        await expectNil { await rig.store.revokePending }
    }

    /// ⚠️ A COORDINATOR BUILT WITHOUT A REVOKE CLIENT STILL TRACKS THE RESCUE:
    /// it lands in the outbox, and the launch drain, which has a real client,
    /// revokes it.
    func testWithoutACoordinatorRevokeClientTheRescueWaitsInTheOutbox() async {
        let client = ScriptedRevokeClient(script: [.accepted])
        let rig = await rescued(revoke: client, coordinatorRevokes: false)

        await rig.signOut.signOut()

        await expectEqual([String]()) { await client.presented }
        await expectEqual("refresh-2") { await rig.store.revokePending }

        await rig.signOut.drainPendingRevoke()

        await expectEqual(["refresh-2"]) { await client.presented }
        await expectNil { await rig.store.revokePending }
    }

    /// ⛔ `forget()` ON ITS OWN HANDS THE RESCUE OVER TOO, so no caller of it can
    /// drop the live credential.
    func testForgetAloneHandsTheRescueToTheOutbox() async {
        let client = ScriptedRevokeClient(script: [.accepted])
        let rig = await rescued(revoke: client)

        await rig.refresh.forget()

        await expectEqual(["refresh-2"]) { await client.presented }
        await expectNil { await rig.store.revokePending }
        await expectNil { await rig.store.session }
        await expectNil { await rig.refresh.unpersistedSession }
    }

    /// ⛔ A LOGIN THAT LANDS WHILE THE RESCUE'S REVOKE IS ON THE WIRE OWNS THE
    /// STORE: the sign-out's wipe is skipped, so the new session survives.
    func testALoginDuringTheRescueRevokeKeepsItsSession() async {
        let client = HeldRevokeClient()
        let rig = await rescued(revoke: client)

        let forgetting = Task { await rig.refresh.forget() }
        await waitUntil { await client.held }
        await rig.refresh.adopt(AuthFixtures.tokens(index: 9), deviceId: "device-abc")
        await client.release()
        await forgetting.value

        await expectEqual(["refresh-2"]) { await client.presented }
        await expectEqual("refresh-9") { await rig.store.session?.refreshToken }
        await expectEqual(.available("access-9")) { await rig.refresh.accessToken() }
    }

    /// ⚠️ WITHOUT A RESCUE, `forget()` SENDS NOTHING: the stored session is the
    /// caller's to revoke, as before.
    func testForgetWithoutARescueSendsNothing() async {
        let store = SpyTokenStore(session: AuthFixtures.session())
        let client = NeverRevokeClient()
        let refresh = TokenRefreshCoordinator(
            store: store,
            refreshClient: NeverRefreshClient(),
            revokeClient: client,
            now: { AuthFixtures.now }
        )

        await expectNil { await refresh.unpersistedSession }
        await refresh.forget()

        await expectEqual(0) { await client.callCount }
        await expectNil { await store.revokePending }
        await expectNil { await store.session }
    }
}

/// A ``RevokeClient`` whose calls park until released, then accept.
private actor HeldRevokeClient: RevokeClient {
    private(set) var presented: [String] = []
    private(set) var held = false
    private var waiter: CheckedContinuation<Void, Never>?

    func release() {
        waiter?.resume()
        waiter = nil
    }

    func revoke(refreshToken: String) async -> RevokeOutcome {
        presented.append(refreshToken)
        held = true
        await withCheckedContinuation { waiter = $0 }
        return .accepted
    }
}
