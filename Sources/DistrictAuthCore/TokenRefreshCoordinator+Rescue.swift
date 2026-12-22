// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Split out of `TokenRefreshCoordinator.swift`, which sits at SwiftLint's 600-line
/// `file_length` limit. Callers are in that file and this one only.
extension TokenRefreshCoordinator {
    /// The session on disk, or nil when there is none or a sign-out of it did not finish.
    ///
    /// ⛔ A SESSION THE REVOKE OUTBOX NAMES IS SIGNED OUT. ``RevokeOutbox/revoke(_:)`` records the
    /// token before the network and the wipe comes after it, so a process that ends in between
    /// leaves both on disk. Refreshing it at the next launch raced the retried revoke, and the
    /// successor signed the person back in. The wipe is finished here instead, and the entry
    /// stays for the drain. ⚠️ An outbox that cannot be read throws, as an unreadable session does.
    func storedSession() async throws -> PersistedSession? {
        guard let session = try await store.read() else { return nil }
        guard try await store.pendingRevokeToken() == session.refreshToken else { return session }
        try? await store.clear(ifHolding: session.refreshToken)
        await outbox.slot.recordWaiting()
        return nil
    }

    /// Write `session`, and with the one before it off the disk, record the revokes that waited
    /// for that (``RevokeSlot``).
    func persist(_ session: PersistedSession) async throws {
        try await store.write(session)
        await outbox.slot.recordWaiting()
    }

    /// Try again to write a successor an earlier rotation could not persist.
    ///
    /// Best effort: if it still fails, the in-memory copy stays authoritative
    /// and the marker stays set, which is exactly the state
    /// ``adoptRotated(_:deviceId:)`` left behind. ⚠️ THE WRITE IS ALL IT DOES: the
    /// callers clear the marker and the rescue slot behind their own guard.
    func repersistRescuedSession(_ rescued: PersistedSession) async -> Bool {
        do {
            try await persist(rescued)
            return true
        } catch {
            // Deliberately silent. The rescue and the marker both stay, so the
            // next refresh carries the same rescue (CodeRabbit, 2026-11-23).
            return false
        }
    }

    /// What an acquisition whose session was replaced answers; WHY that must not
    /// be terminal is on ``RetryReason/sessionReplaced``: a sign-out left no
    /// session, so terminal stands, and a login left one, on disk or as the rescue.
    func supersededOutcome() async -> AccessTokenOutcome {
        if unpersistedSession != nil {
            return .retryLater(.sessionReplaced)
        }
        // ⛔ THE REPLACEMENT STILL HOLDS THE GATE: a login mid-write, where a terminal noSession would
        // clear live state while it saves, or a sign-out not yet wiped. The retry waits for either;
        // an empty gate means it is done, and the store read answers (CodeRabbit, 2026-11-23).
        if inFlight != nil {
            return .retryLater(.sessionReplaced)
        }
        do {
            if try await store.read() != nil {
                return .retryLater(.sessionReplaced)
            }
            return .reauthRequired(.noSession)
        } catch {
            return .retryLater(.storeUnavailable)
        }
    }

    /// Undo an adoption whose session was replaced while it was being stored.
    ///
    /// ⛔ THE WRITE MAY HAVE LANDED AFTER THE SIGN-OUT'S WIPE, so the store is cleared
    /// if it still holds this successor, and only then: a login since the sign-out
    /// may have written its own. The successor is live server-side, so it goes to
    /// ``revokeLate(_:generation:)`` like any other credential a sign-out leaves behind.
    func discard(_ successor: PersistedSession, generation started: Int) async -> AccessTokenOutcome {
        // Nothing to take back from the rescue slot: every generation change
        // clears the slot in its own prologue before any discarded work resumes,
        // so the slot never holds this successor here.
        // ⛔ ONE STEP, NOT A READ AND THEN A CLEAR: a login can write between the two.
        try? await store.clear(ifHolding: successor.refreshToken)
        await revokeLate(successor.refreshToken, generation: started)
        return await supersededOutcome()
    }

    /// Revoke a successor that arrived after its session `started` ended, through ``outbox``.
    ///
    /// ⛔ EXCEPT WHEN ``forgetDeletedAccount()`` ENDED IT: the deleted account's sessions went
    /// with it, and the outbox is one slot, so a deferred revoke written here would replace an
    /// earlier sign-out's pending entry, which names a session that is still live.
    func revokeLate(_ refreshToken: String, generation started: Int) async {
        guard !endedByDeletion.contains(started) else { return }
        await outbox.revoke(refreshToken)
    }
}
