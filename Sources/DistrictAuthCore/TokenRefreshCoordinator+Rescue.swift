// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Split out of `TokenRefreshCoordinator.swift`, which sits at SwiftLint's 600-line
/// `file_length` limit. Callers are in that file and this one only.
extension TokenRefreshCoordinator {
    /// Try again to write a successor an earlier rotation could not persist.
    ///
    /// Best effort: if it still fails, the in-memory copy stays authoritative
    /// and the marker stays set, which is exactly the state
    /// ``adoptRotated(_:deviceId:)`` left behind. ⚠️ THE WRITE IS ALL IT DOES: the
    /// callers clear the marker and the rescue slot behind their own guard.
    func repersistRescuedSession(_ rescued: PersistedSession) async -> Bool {
        do {
            try await store.write(rescued)
            return true
        } catch {
            // Deliberately silent. The rescue and the marker both stay, so the
            // next refresh carries the same rescue (CodeRabbit, 2026-11-23).
            return false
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
