// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictAuthCore
import Foundation
import XCTest

/// A token request that STARTS while a sign-out's revoke is on the wire.
///
/// ⛔ THE PROPERTY UNDER TEST IS "SIGNED OUT STAYS SIGNED OUT", FOR THE ONE ORDER
/// ``SignOutDuringRefreshTests`` DOES NOT COVER. There the refresh was already running when
/// the sign-out began, and the generation fence ends it. Here the sign-out has already
/// fenced, has emptied the cache and is waiting on the server, with the session still on
/// disk because the wipe comes after the revoke. A request arriving in that window must
/// wait for the sign-out and then find no session: no refresh token presented, no
/// successor minted, nothing cached and nothing written back.
final class RefreshDuringSignOutRevokeTests: XCTestCase {
    private struct Rig {
        let store: RevokeWindowTokenStore
        let refresh: ScriptedRefreshClient
        let revoke: ParkedRevokeClient
        let coordinator: TokenRefreshCoordinator
        let signOut: SignOutCoordinator
    }

    private func makeRig(refreshOpen: Bool = true) -> Rig {
        let store = RevokeWindowTokenStore(session: AuthFixtures.session())
        let refresh = ScriptedRefreshClient(script: [.success(AuthFixtures.tokens(index: 2))], open: refreshOpen)
        let revoke = ParkedRevokeClient()
        let coordinator = TokenRefreshCoordinator(
            store: store,
            refreshClient: refresh,
            revokeClient: revoke,
            now: { AuthFixtures.now }
        )
        let signOut = SignOutCoordinator(coordinator: coordinator, store: store, revokeClient: revoke)
        return Rig(store: store, refresh: refresh, revoke: revoke, coordinator: coordinator, signOut: signOut)
    }

    /// The request runs to completion while the revoke is parked, then the revoke
    /// returns and the sign-out wipes. Nothing may survive it: no answer but noSession,
    /// no cached access token, and no successor the server minted and nobody revokes.
    func testARequestDuringTheRevokeNeitherRefreshesNorKeepsAToken() async {
        let rig = makeRig()
        let signingOut = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.revoke.parked }

        let answers = OutcomeCollector()
        let request = Task {
            let outcome = await rig.coordinator.accessToken()
            await answers.record(outcome)
            return outcome
        }
        // A request that refreshes on its own finishes here; one that waits on the
        // sign-out cannot, and the assertions below hold for either order.
        await settle { await answers.count == 1 }
        await rig.revoke.release()
        await signingOut.value

        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await request.value }
        await expectEqual([], "no refresh token is presented while the sign-out is revoking") {
            await rig.refresh.presented
        }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession), "and no access token is cached") {
            await rig.coordinator.accessToken()
        }
        await expectNil { await rig.store.session }
        let minted = await rig.refresh.presented.isEmpty ? [] : ["refresh-2"]
        let revoked = await rig.revoke.presented
        let owed = await rig.store.revokePending
        for successor in minted {
            XCTAssertTrue(
                revoked.contains(successor) || owed == successor,
                "\(successor) was minted after the sign-out and nothing revokes it"
            )
        }
        await expectEqual(["refresh-1"], "the sign-out revokes the session it ended") { await rig.revoke.presented }
    }

    /// ⛔ AND NOTHING IS WRITTEN AFTER THE WIPE. A store write made by the request is held
    /// until the sign-out has finished, so if there is one it lands last, and the next
    /// launch must still find no session.
    func testARequestDuringTheRevokeLeavesNoSessionForTheNextLaunch() async {
        let rig = makeRig()
        await rig.store.holdWrites()
        let signingOut = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.revoke.parked }

        let request = Task { await rig.coordinator.accessToken() }
        await settle { await rig.store.writeParked }
        await rig.revoke.release()
        await signingOut.value
        await rig.store.releaseWrites()
        _ = await request.value

        await expectNil("the signed-out session is not on disk") { await rig.store.session }
        let nextLaunch = TokenRefreshCoordinator(
            store: rig.store,
            refreshClient: NeverRefreshClient(),
            now: { AuthFixtures.now }
        )
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession), "the next launch finds no session") {
            await nextLaunch.accessToken()
        }
    }

    /// ⚠️ A LOGIN THAT LANDS INSIDE THE SIGN-OUT'S WIPE OWNS THE SESSION, so a request waiting
    /// on the sign-out is not told noSession: that would route to login while one just finished.
    /// The wipe has already emptied the store when it parks, so the login's write survives it.
    func testALoginInsideTheWipeKeepsItsSessionAndIsNotAnsweredNoSession() async {
        let rig = makeRig()
        await rig.store.holdClear()
        let signingOut = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.revoke.parked }
        let request = Task { await rig.coordinator.accessToken() }
        await rig.revoke.release()
        await waitUntil { await rig.store.clearParked }

        await rig.coordinator.adopt(AuthFixtures.tokens(index: 9), deviceId: "device-abc")
        await rig.store.releaseClear()
        await signingOut.value

        let answer = await request.value
        XCTAssertNotEqual(answer, .reauthRequired(.noSession), "a login replaced the signed-out session")
        await expectEqual("refresh-9") { await rig.store.session?.refreshToken }
        await expectEqual(AccessTokenOutcome.available("access-9")) { await rig.coordinator.accessToken() }
        await expectEqual(["refresh-1"]) { await rig.revoke.presented }
        await expectEqual([]) { await rig.refresh.presented }
    }

    // MARK: - The gate during the wipe itself

    /// A sign-out with no revoke suspends in its wipe, with the session still on disk.
    func testARequestDuringAPlainSignOutsWipeFindsNoSession() async {
        await assertARequestDuringTheWipeFindsNoSession { await $0.forget() }
    }

    /// And so does the cleanup of a deleted account.
    func testARequestDuringADeletedAccountsWipeFindsNoSession() async {
        await assertARequestDuringTheWipeFindsNoSession { await $0.forgetDeletedAccount() }
    }

    private func assertARequestDuringTheWipeFindsNoSession(
        _ end: @escaping @Sendable (TokenRefreshCoordinator) async -> Void
    ) async {
        let rig = makeRig()
        await rig.store.holdClear(beforeWiping: true)
        let ending = Task { await end(rig.coordinator) }
        await waitUntil { await rig.store.clearParked }

        let answers = OutcomeCollector()
        let request = Task {
            let outcome = await rig.coordinator.accessToken()
            await answers.record(outcome)
            return outcome
        }
        await settle { await answers.count == 1 }
        await rig.store.releaseClear()
        await ending.value

        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await request.value }
        await expectEqual([], "no refresh token is presented during the wipe") { await rig.refresh.presented }
        await expectNil { await rig.store.session }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession), "and no access token is cached") {
            await rig.coordinator.accessToken()
        }
        await expectEqual([]) { await rig.revoke.presented }
    }

    // MARK: - The gate after the sign-out is superseded

    /// ⛔ A DELETED-ACCOUNT CLEANUP INSIDE THE REVOKE LEAVES NO GATE BEHIND. The sign-out's task
    /// then ends superseded and does not release the gate itself; ``forgetDeletedAccount()``
    /// released it. Were it left installed, every later request would be handed that finished
    /// task's sessionReplaced, forever.
    func testADeletedAccountCleanupInsideTheRevokeLeavesTheGateOpen() async {
        let rig = makeRig()
        let signingOut = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.revoke.parked }

        await rig.coordinator.forgetDeletedAccount()
        await rig.revoke.release()
        await signingOut.value

        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await rig.coordinator.accessToken() }
        await expectNil { await rig.store.session }
        await expectEqual([]) { await rig.refresh.presented }
    }

    /// ⛔ AND A LOGIN INSIDE THE REVOKE: its own adoption holds and then releases the gate, so
    /// the next request refreshes the login's session rather than replaying a finished task.
    /// The login's access token is already due, so the fast path cannot answer for the gate.
    func testALoginInsideTheRevokeLeavesTheGateOpen() async {
        let rig = makeRig()
        let signingOut = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.revoke.parked }

        await rig.coordinator.adopt(AuthFixtures.tokens(index: 9, accessLifetime: 0), deviceId: "device-abc")
        await rig.revoke.release()
        await signingOut.value

        await expectEqual(AccessTokenOutcome.available("access-2")) { await rig.coordinator.accessToken() }
        await expectEqual(["refresh-9"], "the login's session is the one refreshed") {
            await rig.refresh.presented
        }
        await expectEqual("refresh-2") { await rig.store.session?.refreshToken }
    }

    /// ⛔ A REFRESH FROM BEFORE THE SIGN-OUT THAT LANDS DURING THE REVOKE DOES NOT REOPEN THE
    /// GATE. Its cleanup releases the gate only for its own generation; releasing it here would
    /// let the next request refresh the session still on disk, mid-revoke.
    func testARefreshLandingDuringTheRevokeDoesNotReopenTheGate() async {
        let rig = makeRig(refreshOpen: false)
        let first = Task { await rig.coordinator.accessToken() }
        await waitUntil { await rig.refresh.callCount >= 1 }
        let signingOut = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.revoke.parked }

        await rig.refresh.open()
        await expectEqual(AccessTokenOutcome.retryLater(.sessionReplaced)) { await first.value }

        let answers = OutcomeCollector()
        let next = Task {
            let outcome = await rig.coordinator.accessToken()
            await answers.record(outcome)
            return outcome
        }
        // A reopened gate lets the request through on its own; a held one cannot, see `settle`.
        await settle { await answers.count == 1 }
        await rig.revoke.release()
        await signingOut.value

        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await next.value }
        await expectEqual(["refresh-1"], "only the refresh from before the sign-out reached the wire") {
            await rig.refresh.presented
        }
        await expectNil { await rig.store.session }
        let revoked = await rig.revoke.presented
        XCTAssertTrue(revoked.contains("refresh-2"), "the late successor is revoked: \(revoked)")
    }
}

/// Yield until `condition` holds or the budget runs out, WITHOUT failing.
///
/// ⚠️ NOT ``XCTestCase/waitUntil(iterations:file:line:_:)``, which fails when the condition
/// never holds. Here the condition is the BROKEN order (the request getting through on its
/// own while the revoke is parked); with the gate held the request waits on the sign-out and
/// the condition never becomes true, which is correct. The assertions after it do not depend
/// on which way it went.
private func settle(iterations: Int = 10000, _ condition: () async -> Bool) async {
    for _ in 0 ..< iterations {
        if await condition() {
            return
        }
        await Task.yield()
    }
}

/// A ``RevokeClient`` whose first call parks until released; every call accepts.
private actor ParkedRevokeClient: RevokeClient {
    private(set) var presented: [String] = []
    private(set) var parked = false
    private var waiter: CheckedContinuation<Void, Never>?

    func release() {
        waiter?.resume()
        waiter = nil
    }

    func revoke(refreshToken: String) async -> RevokeOutcome {
        presented.append(refreshToken)
        guard !parked else { return .accepted }
        parked = true
        await withCheckedContinuation { waiter = $0 }
        return .accepted
    }
}

/// A store whose session writes can be held, so a write can be made to land after a wipe.
private actor RevokeWindowTokenStore: TokenStore {
    private(set) var session: PersistedSession?
    private(set) var revokePending: String?
    private(set) var writeParked = false
    private(set) var clearParked = false
    private var pending: String?
    private var holding = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var holdingClear = false
    private var parksBeforeWiping = false
    private var clearWaiter: CheckedContinuation<Void, Never>?

    init(session: PersistedSession?) {
        self.session = session
    }

    func holdWrites() {
        holding = true
    }

    func releaseWrites() {
        holding = false
        let resuming = waiters
        waiters = []
        for waiter in resuming {
            waiter.resume()
        }
    }

    func read() async throws -> PersistedSession? {
        session
    }

    func write(_ session: PersistedSession) async throws {
        if holding {
            writeParked = true
            await withCheckedContinuation { waiters.append($0) }
        }
        self.session = session
    }

    /// Park the next clears: after their wipe, or before it with `beforeWiping`.
    func holdClear(beforeWiping: Bool = false) {
        holdingClear = true
        parksBeforeWiping = beforeWiping
    }

    func releaseClear() {
        holdingClear = false
        clearWaiter?.resume()
        clearWaiter = nil
    }

    /// Parked after the wipe, a write made meanwhile lands after it; parked before, a read
    /// made meanwhile still finds the session.
    func clear() async throws {
        if holdingClear, parksBeforeWiping {
            await parkClear()
        }
        session = nil
        pending = nil
        if holdingClear, !parksBeforeWiping {
            await parkClear()
        }
    }

    private func parkClear() async {
        clearParked = true
        await withCheckedContinuation { clearWaiter = $0 }
    }

    func clear(ifHolding refreshToken: String) async throws {
        guard session?.refreshToken == refreshToken else { return }
        session = nil
        pending = nil
    }

    func pendingRefreshToken() async throws -> String? {
        pending
    }

    func markRefreshPending(_ refreshToken: String) async throws {
        pending = refreshToken
    }

    func clearRefreshPending() async throws {
        pending = nil
    }

    func pendingRevokeToken() async throws -> String? {
        revokePending
    }

    func markRevokePending(_ refreshToken: String) async throws {
        revokePending = refreshToken
    }

    func clearRevokePending() async throws {
        revokePending = nil
    }

    func clearRevokePending(ifHolding refreshToken: String) async throws {
        guard revokePending == refreshToken else { return }
        revokePending = nil
    }
}
