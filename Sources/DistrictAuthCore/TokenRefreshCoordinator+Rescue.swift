// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Split out of `TokenRefreshCoordinator.swift`, which sits at SwiftLint's 600-line
/// `file_length` limit. Callers are in that file only.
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
}
