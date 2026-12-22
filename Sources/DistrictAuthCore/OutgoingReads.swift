// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

/// The store reads by which sign-outs learn which session they are ending.
///
/// ⛔ A LOGIN'S WRITE WAITS FOR THEM. A sign-out can only suspend to read the store, and a login
/// that wrote first had its own new token read and revoked, with the old one left live. The wait
/// is for the read alone, never for the revoke that follows it, which takes as long as the
/// network does. ⚠️ Held by ``TokenRefreshCoordinator``, whose isolation is what makes it safe.
struct OutgoingReads {
    typealias Read = Task<PersistedSession?, Never>

    /// The newest read not yet answered. ⛔ EACH ONE WAITS FOR THE READ BEFORE IT, so waiting for
    /// this one is waiting for all of them.
    private(set) var latest: Read?

    /// Start reading the session a sign-out is ending. A store that throws reads as nil.
    mutating func start(from store: any TokenStore) -> Read {
        let earlier = latest
        let read = Read {
            _ = await earlier?.value
            return try? await store.read()
        }
        latest = read
        return read
    }

    /// Let go of an answered read, and of the refresh token in it, unless a newer one took over.
    mutating func finish(_ read: Read) {
        if latest == read {
            latest = nil
        }
    }
}
