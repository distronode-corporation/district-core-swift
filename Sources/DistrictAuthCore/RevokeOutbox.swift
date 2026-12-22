// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The one way a refresh token is handed to the server for revocation.
///
/// ⛔ SHARED BY ``SignOutCoordinator`` AND ``TokenRefreshCoordinator`` SO THE
/// OUTBOX RULES EXIST ONCE. A sign-out revokes the session it is ending; the
/// refresh coordinator revokes a successor that landed after the sign-out it
/// belonged to. Both have to leave a live credential tracked, and both share the
/// store's single outbox slot.
///
/// ⛔ A HELD ENTRY IS CHASED ONCE MORE WHEN A NEWER TOKEN TAKES ITS SLOT.
/// ``TokenStore`` holds one entry, and a second sign-out in the same process used to
/// replace a deferred first one, dropping a token the server was still honouring.
/// ⚠️ If it still will not drain, the newer token keeps the slot: one slot cannot
/// hold two live credentials, and the newer one has the longer remaining life on the
/// server's sliding 60-day window. The older one is recorded again once the slot is empty,
/// if the process lives that long (``RevokeSlot``).
///
/// ⛔ BUT NOT WHILE THE HELD ENTRY'S SESSION IS STILL ON DISK. Then the newer token waits, in
/// memory, and is recorded when that session is gone (``RevokeSlot``).
///
/// ⛔ AN ACCEPTANCE CLEARS ONLY THE TOKEN IT ACKNOWLEDGES
/// (``TokenStore/clearRevokePending(ifHolding:)``). A drain and a sign-out can each
/// be on the wire at once, and the older one's answer can arrive after the newer
/// token took the slot.
struct RevokeOutbox: Sendable {
    let store: any TokenStore
    let client: any RevokeClient
    /// ⛔ ONE PER COORDINATOR: every outbox over the same session shares its slot.
    let slot: RevokeSlot

    /// How many other tokens one ``revoke(_:)`` presents before its own.
    private static let heldLimit = 3

    init(store: any TokenStore, client: any RevokeClient, slot: RevokeSlot? = nil) {
        self.store = store
        self.client = client
        self.slot = slot ?? RevokeSlot(store: store)
    }

    /// Chase the held entry, if there is one. See
    /// ``SignOutCoordinator/drainPendingRevoke()`` for why it never throws.
    func drain() async {
        guard let pending = try? await store.pendingRevokeToken(), !pending.isEmpty else { return }

        if await client.revoke(refreshToken: pending) == .accepted {
            await settle(pending)
        }
    }

    /// Revoke `refreshToken`, recording it in the outbox first.
    ///
    /// ⛔ DURABLE FIRST, THEN THE NETWORK: the window this closes is a process
    /// death between the revoke and whatever wipes the session next. ⚠️ THE HELD
    /// ENTRY'S RETRY IS NETWORK TOO, so it comes after the write: a death during it
    /// would otherwise leave this session on disk with no record of its sign-out. The
    /// price is the held entry, lost if the process ends during that one retry. Its
    /// session is already off the device, or the entry would not have been replaced.
    /// ⚠️ A TOKEN THAT COULD NOT BE RECORDED STILL SENDS THE REVOKE, whether the slot was
    /// not free or the write threw. This is the opposite of `performRefresh`'s marker
    /// rule, and the asymmetry is the point: a refresh sent without a durable marker can
    /// end in a family revocation, so it must abort. A revoke sent without a durable
    /// outbox entry is strictly better than not sending one; the worst case is the entry
    /// is lost, which is exactly where the credential would be if the call had been skipped.
    ///
    /// ⛔ SETTLING A HELD ENTRY CAN PUT A WAITING TOKEN IN ITS PLACE, so recording again can find
    /// another one, and that is presented too. Each token once, and ``heldLimit`` in all: this
    /// revoke must be sent however many keep coming, and the rest stay with ``RevokeSlot``.
    func revoke(_ refreshToken: String) async {
        var attempt = await slot.record(refreshToken)
        var presented: Set<String> = []

        while let held = attempt.held, presented.count < Self.heldLimit, presented.insert(held).inserted {
            guard await client.revoke(refreshToken: held) == .accepted else { break }
            await settle(held)
            if attempt.recorded {
                break
            }
            attempt = await slot.record(refreshToken)
        }
        if await client.revoke(refreshToken: refreshToken) == .accepted {
            await settle(refreshToken)
        } else if !attempt.recorded {
            await slot.recordOrWait(refreshToken)
        }
        // ⚠️ ON ANY OTHER DEFERRAL THE OUTBOX IS LEFT SET, WHICH IS THE WHOLE MECHANISM.
        // No branch is needed to write it: it is already there.
    }

    /// The server is done with `token`: finish its sign-out on this device, then drop its entry.
    ///
    /// ⛔ THE SESSION FIRST, THE ENTRY SECOND, AND A REFUSED WIPE KEEPS THE ENTRY. While the
    /// session is on disk the entry is what says that it is signed out; without it the next
    /// launch took the session for a live one, and offline it looked signed in. ⚠️ ONLY IF THE
    /// STORE STILL HOLDS THIS TOKEN: a login since then has its own session there.
    private func settle(_ token: String) async {
        do {
            try await store.clear(ifHolding: token)
        } catch {
            return
        }
        try? await store.clearRevokePending(ifHolding: token)
        await slot.recordWaiting(settled: token)
    }
}

/// The revoke client a ``TokenRefreshCoordinator`` uses when none is given.
///
/// ⚠️ IT DEFERS EVERYTHING, WHICH SENDS A LATE SUCCESSOR TO THE OUTBOX rather
/// than dropping it. The launch drain, which is built with a real client, then
/// finishes the job. Nothing goes over the network from here.
struct OutboxOnlyRevokeClient: RevokeClient {
    func revoke(refreshToken _: String) async -> RevokeOutcome {
        .deferred(.notSent)
    }
}
