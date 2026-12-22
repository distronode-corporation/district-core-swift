// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

/// Who may write the store's one outbox entry, and the tokens that may not yet.
///
/// ⛔ AN ENTRY THAT NAMES THE SESSION STILL ON DISK IS NEVER REPLACED. It is the only durable
/// record that the session is signed out: were the process to end, the next launch would refresh
/// it. Such an entry stays until its session is off the disk, and a token that comes meanwhile (a
/// login replaced before it was written, a rescued successor) WAITS HERE, IN MEMORY.
///
/// ⚠️ WHAT IS LOST IF THE PROCESS ENDS MEANWHILE is the record of the waiting token, not the
/// attempt to revoke it: ``RevokeOutbox/revoke(_:)`` presents it either way. If that was deferred
/// too, nothing presents it again, and it stays valid until the service expires it. It is not a
/// session the next launch could resume: that one is on disk, and the entry names it.
///
/// ⛔ A TOKEN WHOSE ENTRY A NEWER ONE TOOK IS KEPT HERE TOO, until the service accepts it. It
/// comes back only into an empty slot, so two tokens that are both deferred do not take turns.
///
/// ⛔ ONE STEP AT A TIME, ACROSS ALL OF A COORDINATOR'S REVOKES: looking and then writing is two
/// store calls, and a second revoke between them would have its entry overwritten unseen. This
/// is why they share one of these.
actor RevokeSlot {
    struct Attempt {
        /// Another token's entry, found in the slot. Nil for an empty one.
        let held: String?
        let recorded: Bool
    }

    private let store: any TokenStore
    private var last: Task<Void, Never>?
    private var waiting: [String] = []
    private var replaced: [String] = []

    init(store: any TokenStore) {
        self.store = store
    }

    /// Record `token`, unless the entry there names the session on disk or the store refuses.
    func record(_ token: String) async -> Attempt {
        await inTurn { await $0.attempt(token) }
    }

    /// Record `token` now, or as soon as the slot is free.
    func recordOrWait(_ token: String) async {
        await inTurn { slot in
            if await !slot.attempt(token).recorded {
                slot.waiting.append(token)
            }
        }
    }

    /// Record what is waiting. ⛔ CALLED AFTER EVERYTHING THAT TAKES A SIGNED-OUT SESSION OFF THE
    /// DISK, a wipe or a login's write. ⚠️ With several waiting the last one stays, as when a
    /// newer token takes the slot from an older one.
    /// - Parameter settled: the token the service has just accepted, if that is the reason.
    func recordWaiting(settled: String? = nil) async {
        await inTurn { slot in
            slot.replaced.removeAll { $0 == settled }
            let owed = slot.waiting
            slot.waiting = []
            for token in owed where await !slot.attempt(token).recorded {
                slot.waiting.append(token)
            }
            if let older = slot.replaced.last, await slot.isEmpty() {
                _ = await slot.attempt(older)
            }
        }
    }

    // ── Internals ────────────────────────────────────────────────────────────

    /// ⚠️ An actor admits another caller at every `await`, so each call waits for the one before.
    private func inTurn<T: Sendable>(_ work: @escaping @Sendable (isolated RevokeSlot) async -> T) async -> T {
        let earlier = last
        let task = Task {
            await earlier?.value
            return await work(self)
        }
        last = Task { _ = await task.value }
        return await task.value
    }

    /// ⚠️ False when the store cannot say.
    private func isEmpty() async -> Bool {
        do {
            return try await (store.pendingRevokeToken() ?? "").isEmpty
        } catch {
            return false
        }
    }

    private func attempt(_ token: String) async -> Attempt {
        var held: String?
        var free = true
        do {
            if let entry = try await store.pendingRevokeToken(), !entry.isEmpty, entry != token {
                held = entry
                free = try await store.read()?.refreshToken != entry
            }
        } catch {
            // ⚠️ Could not tell, so only the session on disk itself may take the slot.
            free = await (try? store.read())?.refreshToken == token
        }
        guard free else { return Attempt(held: held, recorded: false) }
        do {
            try await store.markRevokePending(token)
            replaced.removeAll { $0 == token }
            if let held {
                replaced.append(held)
            }
            return Attempt(held: held, recorded: true)
        } catch {
            return Attempt(held: held, recorded: false)
        }
    }
}
