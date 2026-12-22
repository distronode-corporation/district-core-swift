// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictAuthCore
import Foundation
import XCTest

/// A token request that is still reading the store when its session is signed out and replaced.
///
/// ⛔ THE PROPERTY UNDER TEST IS "NO SESSION IS SAID ONLY OF THE SESSION THAT WAS ASKED ABOUT".
/// The answer is terminal: the app clears its state and routes to login. A request from before
/// the sign-out finds the outbox naming its session, which is true and no longer matters, because
/// a login has put another one in its place. ⚠️ THE STORE HOLDS THE REQUEST'S OUTBOX READ until
/// the test has run the sign-out and the login to completion, so the order is not left to chance.
final class StaleRequestAfterLoginTests: XCTestCase {
    private struct Rig {
        let store: HeldOutboxReadStore
        let refresh: NeverRefreshClient
        let coordinator: TokenRefreshCoordinator
        let request: Task<AccessTokenOutcome, Never>
    }

    /// A request parked in its outbox read, and its session signed out meanwhile. The revoke is
    /// deferred, so the entry naming the session stays in the outbox.
    private func requestOutlivingItsSession() async -> Rig {
        let store = HeldOutboxReadStore(base: SpyTokenStore(session: AuthFixtures.session()))
        let refresh = NeverRefreshClient()
        let coordinator = TokenRefreshCoordinator(
            store: store,
            refreshClient: refresh,
            now: { AuthFixtures.now }
        )
        let request = Task { await coordinator.accessToken() }
        await waitUntil { await store.readHeld }
        await coordinator.forget(revokingWith: ScriptedRevokeClient(fallback: .deferred(.notSent)))
        await expectEqual("refresh-1", "the outbox names the request's session") { await store.base.revokePending }
        return Rig(store: store, refresh: refresh, coordinator: coordinator, request: request)
    }

    /// The login's access token is served to the old request as it is to any other.
    func testARequestOlderThanALoginIsServedTheLoginsToken() async {
        let rig = await requestOutlivingItsSession()
        await rig.coordinator.adopt(AuthFixtures.tokens(index: 9), deviceId: "device-abc")
        await rig.store.releaseRead()

        await expectEqual(AccessTokenOutcome.available("access-9")) { await rig.request.value }
        await expectEqual("refresh-9", "the login's session is kept") { await rig.store.base.session?.refreshToken }
        await expectEqual(0) { await rig.refresh.callCount }
    }

    /// And with that access token already due there is nothing to serve, so it is asked to retry.
    func testARequestOlderThanALoginWithNothingToServeRetries() async {
        let rig = await requestOutlivingItsSession()
        await rig.coordinator.adopt(AuthFixtures.tokens(index: 9, accessLifetime: 0), deviceId: "device-abc")
        await rig.store.releaseRead()

        await expectEqual(AccessTokenOutcome.retryLater(.sessionReplaced)) { await rig.request.value }
        await expectEqual("refresh-9") { await rig.store.base.session?.refreshToken }
        await expectEqual(0) { await rig.refresh.callCount }
    }

    /// ⚠️ WITH NO LOGIN THE ANSWER IS STILL TERMINAL: the sign-out left nothing to go back to.
    func testARequestOlderThanASignOutAloneFindsNoSession() async {
        let rig = await requestOutlivingItsSession()
        await rig.store.releaseRead()

        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await rig.request.value }
        await expectEqual(0) { await rig.refresh.callCount }
    }
}

/// A store whose FIRST outbox read is held, and answers with what is recorded when released.
private actor HeldOutboxReadStore: TokenStore {
    let base: SpyTokenStore
    private(set) var readHeld = false
    private var waiter: CheckedContinuation<Void, Never>?

    init(base: SpyTokenStore) {
        self.base = base
    }

    func releaseRead() {
        waiter?.resume()
        waiter = nil
    }

    func pendingRevokeToken() async throws -> String? {
        if !readHeld {
            readHeld = true
            await withCheckedContinuation { waiter = $0 }
        }
        return try await base.pendingRevokeToken()
    }

    func read() async throws -> PersistedSession? {
        try await base.read()
    }

    func write(_ session: PersistedSession) async throws {
        try await base.write(session)
    }

    func clear() async throws {
        try await base.clear()
    }

    func clear(ifHolding refreshToken: String) async throws {
        try await base.clear(ifHolding: refreshToken)
    }

    func pendingRefreshToken() async throws -> String? {
        try await base.pendingRefreshToken()
    }

    func markRefreshPending(_ refreshToken: String) async throws {
        try await base.markRefreshPending(refreshToken)
    }

    func clearRefreshPending() async throws {
        try await base.clearRefreshPending()
    }

    func markRevokePending(_ refreshToken: String) async throws {
        try await base.markRevokePending(refreshToken)
    }

    func clearRevokePending() async throws {
        try await base.clearRevokePending()
    }

    func clearRevokePending(ifHolding refreshToken: String) async throws {
        try await base.clearRevokePending(ifHolding: refreshToken)
    }
}
