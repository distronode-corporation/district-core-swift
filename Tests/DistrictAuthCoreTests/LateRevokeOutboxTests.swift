// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictAuthCore
import Foundation
import XCTest

/// A revoke that comes while the outbox names the session still on disk.
///
/// ⛔ THE PROPERTY UNDER TEST IS "THE ENTRY OF A SIGNED-OUT SESSION LASTS AS LONG AS THE SESSION
/// DOES". The outbox holds one entry, and for a session waiting to be wiped it is the only durable
/// record that it is signed out. Every other revoke waits for it, and is still sent and recorded.
///
/// The late token here is a login's whose write was refused: `refresh-1` is on disk with its
/// sign-out waiting on the network, and `refresh-9` is held in memory only.
final class LateRevokeOutboxTests: XCTestCase {
    private struct Rig {
        let store: SpyTokenStore
        let client: RecordingRevokeClient
        let coordinator: TokenRefreshCoordinator
        let signingOut: Task<Void, Never>

        func finish() async {
            await client.release()
            await signingOut.value
        }
    }

    /// - Parameter answers: what the service says after the first sign-out's revoke, in order.
    private func unwrittenLoginDuringASignOut(answers: [RevokeOutcome]) async -> Rig {
        let store = SpyTokenStore(session: AuthFixtures.session())
        let client = RecordingRevokeClient(store: store, answers: answers)
        let coordinator = TokenRefreshCoordinator(
            store: store,
            refreshClient: NeverRefreshClient(),
            revokeClient: client,
            now: { AuthFixtures.now }
        )
        let signingOut = Task { await coordinator.forget(revokingWith: client) }
        await waitUntil { await client.parked }
        await store.failNextWrites(1)
        await coordinator.adopt(AuthFixtures.tokens(index: 9), deviceId: "device-abc")
        await expectEqual("refresh-1") { await store.session?.refreshToken }
        await expectEqual("refresh-1") { await store.revokePending }
        await expectEqual("refresh-9") { await coordinator.unpersistedSession?.refreshToken }
        return Rig(store: store, client: client, coordinator: coordinator, signingOut: signingOut)
    }

    /// The late token is sent with the older entry still in place, and recorded after the wipe.
    func testALateRevokeWaitsForTheWipeAndIsThenRecorded() async {
        let rig = await unwrittenLoginDuringASignOut(answers: [.deferred(.notSent), .deferred(.notSent)])

        await rig.coordinator.forget(revokingWith: rig.client)

        await expectEqual(["refresh-1", "refresh-1", "refresh-9"]) { await rig.client.presented }
        await expectEqual(["refresh-1", "refresh-1", "refresh-1"], "the entry outlives every revoke") {
            await rig.client.entries
        }
        await expectNil { await rig.store.session }
        await expectEqual("refresh-9", "nothing accepted it, so the next launch has to") {
            await rig.store.revokePending
        }
        await rig.finish()
        await expectEqual("refresh-9", "and the older answer does not clear it") { await rig.store.revokePending }
    }

    /// ⛔ AND ONCE THE OLDER SESSION IS OFF THE DISK THE TOKEN IS RECORDED BEFORE IT IS SENT.
    func testAnAcceptedOlderEntryMakesRoomBeforeTheLateTokenIsSent() async {
        let rig = await unwrittenLoginDuringASignOut(answers: [.accepted, .accepted])

        await rig.coordinator.forget(revokingWith: rig.client)

        await expectEqual(["refresh-1", "refresh-1", "refresh-9"]) { await rig.client.presented }
        await expectEqual(["refresh-1", "refresh-1", "refresh-9"]) { await rig.client.entries }
        await expectNil { await rig.store.session }
        await expectNil { await rig.store.revokePending }
        await rig.finish()
    }

    /// The same for a login that revokes the unwritten one before it: its write makes the room.
    func testALoginsWriteMakesRoomForTheLateToken() async {
        let rig = await unwrittenLoginDuringASignOut(answers: [.deferred(.notSent), .deferred(.notSent)])

        await rig.coordinator.adopt(AuthFixtures.tokens(index: 10), deviceId: "device-abc")

        await expectEqual(["refresh-1", "refresh-1", "refresh-1"]) { await rig.client.entries }
        await expectEqual("refresh-10") { await rig.store.session?.refreshToken }
        await expectEqual("refresh-9") { await rig.store.revokePending }
        await rig.finish()
        await expectEqual("refresh-10") { await rig.store.session?.refreshToken }
    }

    /// ⛔ A REFUSED WIPE KEEPS THE OLDER ENTRY, and the request that finishes the sign-out later
    /// makes the room.
    func testARefusedWipeKeepsTheEntryUntilTheSessionIsGone() async {
        let rig = await unwrittenLoginDuringASignOut(answers: [.deferred(.notSent), .deferred(.notSent)])
        await rig.store.failClears(true)

        await rig.coordinator.forget(revokingWith: rig.client)

        await expectEqual("refresh-1") { await rig.store.session?.refreshToken }
        await expectEqual("refresh-1") { await rig.store.revokePending }

        await rig.store.failClears(false)
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await rig.coordinator.accessToken() }
        await expectNil { await rig.store.session }
        await expectEqual("refresh-9") { await rig.store.revokePending }
        await rig.finish()
    }

    /// ⚠️ AN OUTBOX THAT CANNOT BE READ MAY NAME THE SESSION ON DISK, so a late token does not
    /// replace it on a guess. It is sent all the same, and recorded once the outbox reads.
    func testAnUnreadableOutboxIsNotReplacedByALateToken() async {
        let rig = await unwrittenLoginDuringASignOut(answers: [.deferred(.notSent)])
        await rig.store.failRevokeReads(true)
        await rig.store.failClears(true)

        await rig.coordinator.forget(revokingWith: rig.client)

        await expectEqual(["refresh-1", "refresh-9"]) { await rig.client.presented }
        await expectEqual("refresh-1") { await rig.store.revokePending }

        await rig.store.failRevokeReads(false)
        await rig.store.failClears(false)
        await rig.coordinator.forget()
        await expectEqual("refresh-9") { await rig.store.revokePending }
        await rig.finish()
    }

    /// ⛔ BUT THE SESSION ON DISK ITSELF IS RECORDED EVEN THEN: whatever the entry says, this one
    /// is what the next launch must not resume.
    func testAnUnreadableOutboxStillRecordsTheSessionBeingSignedOut() async {
        let store = SpyTokenStore(session: AuthFixtures.session())
        await store.failRevokeReads(true)
        let client = ScriptedRevokeClient(fallback: .deferred(.notSent))
        let coordinator = TokenRefreshCoordinator(
            store: store,
            refreshClient: NeverRefreshClient(),
            now: { AuthFixtures.now }
        )

        await coordinator.forget(revokingWith: client)

        await expectEqual("refresh-1") { await store.revokePending }
    }
}

/// A token that loses the outbox's one entry to another before the service accepted it.
///
/// ⛔ THE PROPERTY UNDER TEST: A TOKEN THAT LATER REVOKES FIND IN THE OUTBOX IS KEPT. It is presented,
/// or it is recorded again when the slot is free.
final class ReplacedRevokeEntryTests: XCTestCase {
    /// ⛔ THE ENTRY A SIGN-OUT FINDS WHEN IT RECORDS AGAIN IS PRESENTED TOO. Two logins, `refresh-9`
    /// and `refresh-10`, could not be written during the sign-out of `refresh-1`, so 9 waits in
    /// memory. The next sign-out gets 1 accepted, which puts 9 in the slot, and then takes it for 10.
    func testAWaitingTokenThatTakesTheSlotAndLosesItIsStillPresented() async {
        let store = SpyTokenStore(session: AuthFixtures.session())
        let client = RecordingRevokeClient(
            store: store,
            answers: [.deferred(.notSent), .deferred(.notSent), .accepted, .deferred(.notSent), .accepted, .accepted]
        )
        let coordinator = coordinator(store, client)
        let signingOut = Task { await coordinator.forget(revokingWith: client) }
        await waitUntil { await client.parked }
        await store.failNextWrites(2)
        await coordinator.adopt(AuthFixtures.tokens(index: 9), deviceId: "device-abc")
        await coordinator.adopt(AuthFixtures.tokens(index: 10), deviceId: "device-abc")
        await expectEqual(["refresh-1", "refresh-1", "refresh-9"]) { await client.presented }

        await coordinator.forget(revokingWith: client)

        await expectEqual(["refresh-1", "refresh-9", "refresh-10"]) { await Array(client.presented.dropFirst(3)) }
        await expectEqual("refresh-9", "still owed, so recorded again") { await store.revokePending }

        await client.release()
        await signingOut.value
        await SignOutCoordinator(coordinator: coordinator, store: store, revokeClient: client).drainPendingRevoke()
        await expectEqual("refresh-9") { await client.presented.last }
        await expectNil("and nothing accepted comes back") { await store.revokePending }
    }

    /// ⛔ AN EARLIER SIGN-OUT'S TOKEN COMES BACK once the newer one is accepted, and not before:
    /// not while the newer entry is there, and not when the outbox cannot be read.
    func testADeferredEntryIsRecordedAgainOnlyIntoAnEmptySlot() async {
        let store = SpyTokenStore(session: AuthFixtures.session())
        let client = ScriptedRevokeClient(fallback: .deferred(.notSent))
        let coordinator = coordinator(store, client)
        await coordinator.forget(revokingWith: client)
        await coordinator.adopt(AuthFixtures.tokens(index: 2), deviceId: "device-abc")
        await coordinator.forget(revokingWith: client)
        await expectEqual("refresh-2") { await store.revokePending }

        await coordinator.forget()
        await store.failRevokeReads(true)
        await coordinator.forget()
        await store.failRevokeReads(false)
        await expectEqual("refresh-2") { await store.revokePending }

        let accepting = ScriptedRevokeClient()
        let signOut = SignOutCoordinator(coordinator: coordinator, store: store, revokeClient: accepting)
        await signOut.drainPendingRevoke()
        await expectEqual("refresh-1") { await store.revokePending }
        await signOut.drainPendingRevoke()
        await expectNil { await store.revokePending }
    }

    /// ⛔ A REVOKE IS SENT HOWEVER MANY OTHERS KEEP COMING. Here every answer finds another
    /// signed-out session on the disk with its entry.
    func testARevokeIsSentWhenOthersKeepTakingTheSlot() async {
        let store = SpyTokenStore(session: AuthFixtures.session(), revokePending: "refresh-1")
        let client = CrowdingRevokeClient(store: store)

        await RevokeOutbox(store: store, client: client).revoke("refresh-99")

        await expectEqual(["refresh-1", "refresh-2", "refresh-3", "refresh-99"]) { await client.presented }
        await expectEqual("refresh-5", "the last one is left for the drain") { await store.revokePending }
    }

    private func coordinator(_ store: SpyTokenStore, _ client: some RevokeClient) -> TokenRefreshCoordinator {
        TokenRefreshCoordinator(
            store: store,
            refreshClient: NeverRefreshClient(),
            revokeClient: client,
            now: { AuthFixtures.now }
        )
    }
}

/// The server accepts a revoke, and the device has not wiped the session yet.
///
/// ⛔ THE PROPERTY UNDER TEST IS "THE SESSION GOES BEFORE ITS ENTRY". An entry dropped first left
/// a session on disk with nothing saying that it was signed out.
final class AcceptedRevokeWipeTests: XCTestCase {
    private struct App {
        let coordinator: TokenRefreshCoordinator
        let signOut: SignOutCoordinator
        let refresh: NeverRefreshClient
    }

    private func launch(_ store: SpyTokenStore, _ revoke: some RevokeClient) -> App {
        let refresh = NeverRefreshClient()
        let coordinator = TokenRefreshCoordinator(store: store, refreshClient: refresh, now: { AuthFixtures.now })
        let signOut = SignOutCoordinator(coordinator: coordinator, store: store, revokeClient: revoke)
        return App(coordinator: coordinator, signOut: signOut, refresh: refresh)
    }

    /// The process ended during the sign-out, and the launch drain is answered before the
    /// first token request: that request finds no session and sends nothing.
    func testTheDrainWipesTheSessionItFinishesSigningOut() async {
        let store = SpyTokenStore(session: AuthFixtures.session(), revokePending: "refresh-1")
        let app = launch(store, ScriptedRevokeClient())

        await app.signOut.drainPendingRevoke()

        await expectNil { await store.session }
        await expectNil { await store.revokePending }
        await expectEqual([.readRevoke, .clearIfHolding, .clearRevokePendingIfHolding]) { await store.operations }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await app.coordinator.accessToken() }
        await expectEqual(0) { await app.refresh.callCount }
    }

    /// ⛔ A REFUSED WIPE KEEPS THE ENTRY, so the session is still known to be signed out.
    func testARefusedWipeKeepsTheDrainedEntry() async {
        let store = SpyTokenStore(session: AuthFixtures.session(), revokePending: "refresh-1")
        await store.failClears(true)
        let app = launch(store, ScriptedRevokeClient())

        await app.signOut.drainPendingRevoke()

        await expectEqual("refresh-1") { await store.revokePending }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await app.coordinator.accessToken() }
        await expectEqual(0) { await app.refresh.callCount }
    }

    /// And so does a sign-out's own, with both of its wipes refused.
    func testARefusedWipeKeepsAnAcceptedSignOutsEntry() async {
        let store = SpyTokenStore(session: AuthFixtures.session())
        await store.failClears(true)
        let app = launch(store, ScriptedRevokeClient())

        await app.signOut.signOut()

        await expectEqual("refresh-1") { await store.revokePending }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await app.coordinator.accessToken() }
        await expectEqual(0) { await app.refresh.callCount }
    }

    /// ⚠️ A LOGIN WHILE THE DRAIN IS ON THE WIRE KEEPS ITS SESSION: the wipe is of the drained
    /// token's session, not of whatever is stored.
    func testALoginDuringTheDrainSurvivesIt() async {
        let store = SpyTokenStore(session: AuthFixtures.session(), revokePending: "refresh-1")
        let revoke = RecordingRevokeClient(store: store, answers: [])
        let app = launch(store, revoke)
        let draining = Task { await app.signOut.drainPendingRevoke() }
        await waitUntil { await revoke.parked }

        await app.coordinator.adopt(AuthFixtures.tokens(index: 9), deviceId: "device-abc")
        await revoke.release()
        await draining.value

        await expectEqual("refresh-9") { await store.session?.refreshToken }
        await expectNil { await store.revokePending }
        await expectEqual(AccessTokenOutcome.available("access-9")) { await app.coordinator.accessToken() }
    }
}

/// A ``RevokeClient`` whose first call parks until released and then accepts. Later calls answer
/// from `answers`. Notes what the outbox named as each token was sent.
private actor RecordingRevokeClient: RevokeClient {
    private(set) var presented: [String] = []
    private(set) var entries: [String?] = []
    private(set) var parked = false
    private let store: SpyTokenStore
    private var answers: [RevokeOutcome]
    private var waiter: CheckedContinuation<Void, Never>?

    init(store: SpyTokenStore, answers: [RevokeOutcome]) {
        self.store = store
        self.answers = answers
    }

    func release() {
        waiter?.resume()
        waiter = nil
    }

    func revoke(refreshToken: String) async -> RevokeOutcome {
        presented.append(refreshToken)
        await entries.append(store.revokePending)
        guard parked else {
            parked = true
            await withCheckedContinuation { waiter = $0 }
            return .accepted
        }
        return answers.removeFirst()
    }
}

/// Accepts everything, and each time leaves another signed-out session and its entry in the store.
/// ⚠️ It stops after ten, so that a revoke without a limit fails its test instead of hanging it.
private actor CrowdingRevokeClient: RevokeClient {
    private(set) var presented: [String] = []
    private let store: SpyTokenStore

    init(store: SpyTokenStore) {
        self.store = store
    }

    func revoke(refreshToken: String) async -> RevokeOutcome {
        presented.append(refreshToken)
        if presented.count < 10 {
            let next = "refresh-\(presented.count + 1)"
            try? await store.write(AuthFixtures.session(refreshToken: next))
            try? await store.markRevokePending(next)
        }
        return .accepted
    }
}
