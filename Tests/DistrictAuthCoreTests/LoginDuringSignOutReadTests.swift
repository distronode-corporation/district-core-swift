// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictAuthCore
import Foundation
import XCTest

/// A login that starts before the sign-out ahead of it has read the session it is ending.
///
/// ⛔ THE PROPERTY UNDER TEST IS "A SIGN-OUT REVOKES THE SESSION IT ENDS, NEVER THE ONE THAT
/// REPLACES IT". The sign-out learns which token to revoke from the store, and that read is a
/// suspension point: a login whose write got in first had its brand-new refresh token read and
/// revoked, while the old one stayed live. ⚠️ THE STORE HOLDS THE READ until the login's write
/// has arrived or has had every chance to, so the order is set by the test, not by priorities.
final class LoginDuringSignOutReadTests: XCTestCase {
    private struct Rig {
        let store: HeldReadTokenStore
        let revoke: GatedRevokeClient
        let coordinator: TokenRefreshCoordinator
        let signOut: SignOutCoordinator
    }

    private func makeRig(revokeOpen: Bool = true) -> Rig {
        let store = HeldReadTokenStore(session: AuthFixtures.session())
        let revoke = GatedRevokeClient(open: revokeOpen)
        let coordinator = TokenRefreshCoordinator(
            store: store,
            refreshClient: NeverRefreshClient(),
            revokeClient: revoke,
            now: { AuthFixtures.now }
        )
        let signOut = SignOutCoordinator(coordinator: coordinator, store: store, revokeClient: revoke)
        return Rig(store: store, revoke: revoke, coordinator: coordinator, signOut: signOut)
    }

    private func logIn(_ rig: Rig) -> Task<Void, Never> {
        Task { await rig.coordinator.adopt(AuthFixtures.tokens(index: 9), deviceId: "device-abc") }
    }

    /// Give a write every chance to reach the store. With the login waiting on the read it
    /// cannot, and the assertions afterwards hold whichever way it went.
    private func letAWriteArrive(_ store: HeldReadTokenStore) async {
        for _ in 0 ..< 10000 {
            if await store.writes > 0 {
                return
            }
            await Task.yield()
        }
    }

    /// ⛔ THE OLD TOKEN IS REVOKED AND THE LOGIN'S IS NOT. And the login is not held up by the
    /// revoke itself, which can take as long as the network does: the client answers nothing
    /// here until the login has finished.
    func testTheSignOutRevokesTheOldSessionAndTheLoginWaitsOnlyForTheRead() async {
        let rig = makeRig(revokeOpen: false)
        let signingOut = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.store.readHeld }
        let login = logIn(rig)
        await letAWriteArrive(rig.store)
        await rig.store.releaseRead()

        await waitUntil { await rig.revoke.presented.count == 1 }
        await waitUntil { await rig.store.session?.refreshToken == "refresh-9" }
        await login.value
        await expectFalse("the login finished with the revoke still unanswered") { await rig.revoke.isOpen }
        await expectEqual(AccessTokenOutcome.available("access-9")) { await rig.coordinator.accessToken() }

        await rig.revoke.open()
        await signingOut.value

        await expectEqual(["refresh-1"]) { await rig.revoke.presented }
        await expectEqual("refresh-9", "the login's session is kept") { await rig.store.session?.refreshToken }
        await expectNil("and nothing is owed for it") { await rig.store.revokePending }
    }

    /// Two sign-outs, the first one's read still held, then a login: it waits for both reads,
    /// not only for the later sign-out's.
    func testALoginAfterTwoSignOutsIsRevokedByNeither() async {
        let rig = makeRig()
        let first = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.store.readHeld }
        let second = Task { await rig.signOut.signOut() }
        // The second sign-out's prologue has to run before the login's; its read, if it is
        // not queued behind the first, shows that it has.
        await settleReads(rig.store)
        let login = logIn(rig)
        await letAWriteArrive(rig.store)
        await rig.store.releaseRead()
        await first.value
        await second.value
        await login.value

        let revoked = await rig.revoke.presented
        XCTAssertFalse(revoked.contains("refresh-9"), "the login's token was revoked: \(revoked)")
        XCTAssertTrue(revoked.contains("refresh-1"), "the old session was not: \(revoked)")
        await expectEqual("refresh-9") { await rig.store.session?.refreshToken }
    }

    /// Sign-out, login, sign-out, all before the first read is answered: both sessions end,
    /// both are revoked, and nothing is left behind. ⛔ AND THE LOGIN IS NEVER WRITTEN: it was
    /// replaced while it waited, and its write could land over whatever replaced it.
    func testASignOutAfterThatLoginEndsBothSessions() async {
        let rig = makeRig()
        let first = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.store.readHeld }
        let firstGate = await rig.coordinator.inFlight
        let login = logIn(rig)
        await waitUntil { await rig.coordinator.inFlight != firstGate }
        await letAWriteArrive(rig.store)
        let loginGate = await rig.coordinator.inFlight
        let second = Task { await rig.signOut.signOut() }
        // Its read is queued behind the first, so the gate changing hands is what shows it began.
        await waitUntil { await rig.coordinator.inFlight != loginGate }
        await rig.store.releaseRead()
        await first.value
        await login.value
        await second.value

        await expectEqual(0, "the replaced login is not written") { await rig.store.writes }
        let revoked = await Set(rig.revoke.presented)
        XCTAssertEqual(revoked, ["refresh-1", "refresh-9"])
        await expectNil { await rig.store.session }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await rig.coordinator.accessToken() }
    }

    /// ⛔ THE REPLACED LOGIN'S LATE REVOKE DOES NOT TAKE THE OUTBOX ENTRY OF THE SESSION STILL ON
    /// DISK. Both sign-outs are waiting on the network, so the old session is there and its entry
    /// is all that says it is signed out. The login's undo is held until that entry is written.
    func testAReplacedLoginsRevokeKeepsTheEntryOfTheSessionOnDisk() async {
        let rig = makeRig(revokeOpen: false)
        await rig.store.holdUndo()
        let first = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.store.readHeld }
        let firstGate = await rig.coordinator.inFlight
        let login = logIn(rig)
        await waitUntil { await rig.coordinator.inFlight != firstGate }
        let loginGate = await rig.coordinator.inFlight
        let second = Task { await rig.signOut.signOut() }
        await waitUntil { await rig.coordinator.inFlight != loginGate }
        await rig.store.releaseRead()
        await waitUntil { await rig.store.undoHeld }
        await waitUntil { await rig.revoke.presented == ["refresh-1", "refresh-1"] }
        await rig.store.releaseUndo()
        // The login's revoke is on the wire, so it has written what it was going to write.
        await waitUntil { await rig.revoke.presented.count == 3 }

        await expectEqual("refresh-1", "the wipe waits for the revokes") { await rig.store.session?.refreshToken }
        await expectEqual("refresh-1", "the entry of the session on disk") { await rig.store.revokePending }
        // The process ends here: the next launch finds a signed-out session.
        let disk = await SpyTokenStore(session: rig.store.session, revokePending: rig.store.revokePending)
        let launch = TokenRefreshCoordinator(
            store: disk,
            refreshClient: NeverRefreshClient(),
            now: { AuthFixtures.now }
        )
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await launch.accessToken() }

        // And if it lives, the login's token is revoked too and nothing is left behind.
        await rig.revoke.open()
        await first.value
        await login.value
        await second.value
        let revoked = await Set(rig.revoke.presented)
        XCTAssertEqual(revoked, ["refresh-1", "refresh-9"])
        await expectNil { await rig.store.session }
        await expectNil { await rig.store.revokePending }
    }

    /// ⚠️ A FINISHED READ HOLDS UP NOBODY AND IS NOT REUSED: a later sign-out reads the session
    /// that is stored then, not the one an earlier sign-out saw.
    func testALaterSignOutRevokesTheLaterSession() async {
        let rig = makeRig()
        await rig.store.releaseRead()
        await rig.signOut.signOut()
        await logIn(rig).value
        await rig.signOut.signOut()

        await expectEqual(["refresh-1", "refresh-9"]) { await rig.revoke.presented }
        await expectNil { await rig.store.session }
    }

    private func settleReads(_ store: HeldReadTokenStore) async {
        for _ in 0 ..< 10000 {
            if await store.reads > 1 {
                return
            }
            await Task.yield()
        }
    }
}

/// A ``RevokeClient`` that answers nothing until opened, then accepts.
private actor GatedRevokeClient: RevokeClient {
    private(set) var presented: [String] = []
    private(set) var isOpen: Bool
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(open: Bool) {
        isOpen = open
    }

    func open() {
        isOpen = true
        let resuming = waiters
        waiters = []
        for waiter in resuming {
            waiter.resume()
        }
    }

    func revoke(refreshToken: String) async -> RevokeOutcome {
        presented.append(refreshToken)
        if !isOpen {
            await withCheckedContinuation { waiters.append($0) }
        }
        return .accepted
    }
}

/// A store whose FIRST session read is held, and answers with what is stored when released.
private actor HeldReadTokenStore: TokenStore {
    private(set) var session: PersistedSession?
    private(set) var revokePending: String?
    private(set) var reads = 0
    private(set) var writes = 0
    private(set) var readHeld = false
    private var pending: String?
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?
    private(set) var undoHeld = false
    private var holdingUndo = false
    private var undoWaiter: CheckedContinuation<Void, Never>?

    init(session: PersistedSession?) {
        self.session = session
    }

    func releaseRead() {
        released = true
        waiter?.resume()
        waiter = nil
    }

    /// Hold the next ``clear(ifHolding:)``, the first thing a replaced login does.
    func holdUndo() {
        holdingUndo = true
    }

    func releaseUndo() {
        undoWaiter?.resume()
        undoWaiter = nil
    }

    func read() async throws -> PersistedSession? {
        reads += 1
        if reads == 1, !released {
            readHeld = true
            await withCheckedContinuation { waiter = $0 }
        }
        return session
    }

    func write(_ session: PersistedSession) async throws {
        writes += 1
        self.session = session
    }

    func clear() async throws {
        session = nil
        pending = nil
    }

    func clear(ifHolding refreshToken: String) async throws {
        if holdingUndo {
            holdingUndo = false
            undoHeld = true
            await withCheckedContinuation { undoWaiter = $0 }
        }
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
