// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictAuthCore
import Foundation
import XCTest

/// The process ends while a sign-out's revoke is on the wire, and the app is launched again.
///
/// ⛔ THE PROPERTY UNDER TEST IS "SIGNED OUT STAYS SIGNED OUT", ACROSS A PROCESS DEATH. The wipe
/// comes after the revoke, so the session is still on disk, and the only durable record of the
/// sign-out is the outbox entry naming its token. The next launch checks the session and drains
/// the outbox side by side; a refresh that wins mints a successor the retried revoke does not
/// name, because the service revokes the one row it is presented with.
final class KilledDuringSignOutTests: XCTestCase {
    /// What the disk holds at the moment the process dies with the first revoke unanswered.
    private func diskAfterAKill(earlierEntry: String? = nil) async -> SpyTokenStore {
        let store = SpyTokenStore(session: AuthFixtures.session(), revokePending: earlierEntry)
        let revoke = UnansweredRevokeClient()
        let coordinator = TokenRefreshCoordinator(
            store: store,
            refreshClient: NeverRefreshClient(),
            now: { AuthFixtures.now }
        )
        let signingOut = Task {
            await SignOutCoordinator(coordinator: coordinator, store: store, revokeClient: revoke).signOut()
        }
        await waitUntil { await revoke.parked }
        let disk = await SpyTokenStore(
            session: store.session,
            pending: store.pending,
            revokePending: store.revokePending
        )
        // The dead process's sign-out is let go only so that its task does not leak; it
        // writes to its own store, not to the copy the next launch reads.
        await revoke.release()
        await signingOut.value
        return disk
    }

    private func launch(_ store: some TokenStore, _ refresh: ScriptedRefreshClient) -> TokenRefreshCoordinator {
        TokenRefreshCoordinator(store: store, refreshClient: refresh, now: { AuthFixtures.now })
    }

    /// The session check runs before the drain has presented anything.
    func testTheNextLaunchDoesNotRefreshTheSessionBeingSignedOut() async {
        let disk = await diskAfterAKill()
        await expectEqual("refresh-1", "the sign-out is on record") { await disk.revokePending }
        let refresh = ScriptedRefreshClient(script: [.success(AuthFixtures.tokens(index: 2))])
        let coordinator = launch(disk, refresh)

        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await coordinator.accessToken() }

        await expectEqual([], "its refresh token is not presented") { await refresh.presented }
        await expectNil("the interrupted wipe is finished") { await disk.session }
        // The record outlives the wipe, so the drain still ends the session on the service.
        let revoke = ScriptedRevokeClient()
        await SignOutCoordinator(coordinator: coordinator, store: disk, revokeClient: revoke).drainPendingRevoke()
        await expectEqual(["refresh-1"]) { await revoke.presented }
        await expectNil { await disk.revokePending }
    }

    /// ⛔ AND WHEN THE PROCESS DIES WHILE AN EARLIER SIGN-OUT'S ENTRY IS BEING RETRIED. The
    /// session ending now has to be on record before anything goes over the network.
    func testAKillDuringAnEarlierEntrysRetryIsStillASignOut() async {
        let disk = await diskAfterAKill(earlierEntry: "refresh-0")
        let refresh = ScriptedRefreshClient(script: [.success(AuthFixtures.tokens(index: 2))])
        let coordinator = launch(disk, refresh)

        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await coordinator.accessToken() }

        await expectEqual([]) { await refresh.presented }
        await expectNil { await disk.session }
        await expectEqual("refresh-1") { await disk.revokePending }
    }

    /// ⚠️ ONLY THE SESSION THE ENTRY NAMES. A login after a deferred sign-out leaves that
    /// sign-out's entry in the slot, and the login's session refreshes as usual.
    func testAnEntryForAnotherSessionDoesNotEndThisOne() async {
        let store = SpyTokenStore(session: AuthFixtures.session(), revokePending: "refresh-0")
        let refresh = ScriptedRefreshClient(script: [.success(AuthFixtures.tokens(index: 2))])

        await expectEqual(AccessTokenOutcome.available("access-2")) {
            await launch(store, refresh).accessToken()
        }

        await expectEqual("refresh-2") { await store.session?.refreshToken }
        await expectEqual("refresh-0") { await store.revokePending }
    }

    // MARK: - An outbox that cannot be read

    /// ⛔ "COULD NOT CHECK" IS NEITHER ANSWER. An outbox that throws may name this session, so it is
    /// not refreshed, and it may not, so it is not wiped. The next request asks again.
    func testAnUnreadableOutboxIsRetriedAndKeepsTheSession() async {
        let store = SpyTokenStore(session: AuthFixtures.session())
        await store.failRevokeReads(true)
        let refresh = ScriptedRefreshClient(script: [.success(AuthFixtures.tokens(index: 2))])
        let coordinator = launch(store, refresh)

        await expectEqual(AccessTokenOutcome.retryLater(.storeUnavailable)) { await coordinator.accessToken() }
        await expectEqual([], "nothing is presented on a guess") { await refresh.presented }
        await expectEqual("refresh-1", "and nothing is wiped on one") { await store.session?.refreshToken }

        await store.failRevokeReads(false)
        await expectEqual(AccessTokenOutcome.available("access-2"), "it recovers with the outbox") {
            await coordinator.accessToken()
        }
    }

    /// And when the outbox reads again and does name the session, the sign-out is finished.
    func testAnUnreadableOutboxThatNamesTheSessionEndsItOnceRead() async {
        let store = SpyTokenStore(session: AuthFixtures.session(), revokePending: "refresh-1")
        await store.failRevokeReads(true)
        let refresh = ScriptedRefreshClient(script: [.success(AuthFixtures.tokens(index: 2))])
        let coordinator = launch(store, refresh)

        await expectEqual(AccessTokenOutcome.retryLater(.storeUnavailable)) { await coordinator.accessToken() }
        await store.failRevokeReads(false)
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await coordinator.accessToken() }

        await expectEqual([]) { await refresh.presented }
        await expectNil { await store.session }
        await expectEqual("refresh-1", "the entry stays for the drain") { await store.revokePending }
    }
}

/// A ``RevokeClient`` that answers nothing until released, and then defers everything.
private actor UnansweredRevokeClient: RevokeClient {
    private(set) var parked = false
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?

    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }

    func revoke(refreshToken _: String) async -> RevokeOutcome {
        if !released {
            parked = true
            await withCheckedContinuation { waiter = $0 }
        }
        return .deferred(.notSent)
    }
}
