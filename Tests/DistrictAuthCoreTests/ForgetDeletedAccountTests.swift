// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictAuthCore
import Foundation
import XCTest

/// The local sign-out for an account the service has DELETED.
///
/// ⛔ NO REVOKE AND NO OUTBOX ENTRY, EVEN FOR A RESCUED SUCCESSOR. The account's
/// sessions went with it, so there is nothing to end on the service, and the
/// outbox is one slot: a deferred revoke written here would replace an earlier
/// sign-out's pending entry, which names a session that IS still live.
final class ForgetDeletedAccountTests: XCTestCase {
    /// Every store operation that reads or writes the revoke outbox.
    static let outboxOperations: [SpyTokenStore.Operation] = [
        .readRevoke, .markRevokePending, .clearRevokePending, .clearRevokePendingIfHolding,
    ]

    /// ⛔ A RESCUED SUCCESSOR IS DROPPED, NOT REVOKED: the client is never called
    /// and the outbox is never touched, yet the device is fully signed out.
    func testARescuedSuccessorIsNeitherRevokedNorRecorded() async {
        let client = ScriptedRevokeClient()
        let rig = await SignOutRescueTests.rescued(revoke: client)
        let before = await rig.store.operations.count

        await rig.refresh.forgetDeletedAccount()

        await expectEqual([]) { await client.presented }
        let all = await rig.store.operations
        let operations = Array(all.dropFirst(before))
        XCTAssertEqual(operations, [.clear], "only the wipe may touch the store: \(operations)")
        await expectNil { await rig.store.revokePending }
        await expectNil { await rig.store.session }
        await expectNil { await rig.refresh.unpersistedSession }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await rig.refresh.accessToken() }
    }

    /// ⛔ AN EARLIER SIGN-OUT'S PENDING REVOKE SURVIVES, and is neither drained
    /// nor replaced: it names another session, which the launch drain still owes.
    func testAnEarlierPendingRevokeIsLeftIntact() async {
        let client = ScriptedRevokeClient()
        let rig = await SignOutRescueTests.rescued(revoke: client)
        try? await rig.store.markRevokePending("refresh-0")
        let before = await rig.store.operations.count

        await rig.refresh.forgetDeletedAccount()

        await expectEqual([]) { await client.presented }
        await expectEqual("refresh-0") { await rig.store.revokePending }
        let all = await rig.store.operations
        let operations = Array(all.dropFirst(before))
        XCTAssertFalse(
            operations.contains { Self.outboxOperations.contains($0) },
            "the outbox was touched: \(operations)"
        )
    }

    /// ⚠️ WITHOUT A RESCUE THE STORED SESSION IS NOT EVEN READ, let alone revoked.
    func testAStoredSessionIsClearedWithoutARevoke() async {
        let client = ScriptedRevokeClient()
        let store = SpyTokenStore(session: AuthFixtures.session())
        let refresh = TokenRefreshCoordinator(
            store: store,
            refreshClient: ScriptedRefreshClient(),
            revokeClient: client,
            now: { AuthFixtures.now }
        )

        await refresh.forgetDeletedAccount()

        await expectEqual([]) { await client.presented }
        await expectEqual([.clear]) { await store.operations }
        await expectNil { await store.session }
        await expectEqual(AccessTokenOutcome.reauthRequired(.noSession)) { await refresh.accessToken() }
    }
}
