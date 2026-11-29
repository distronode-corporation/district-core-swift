// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// base64url encoding without padding, per RFC 7636 Appendix A.
///
/// This is the one piece of PKCE that has no dependency on a hash function.
/// Getting it wrong is a silent auth failure rather than a loud one, the
/// authorisation server simply rejects the exchange, so it is unit-tested
/// against the RFC's own vector.
public enum Base64URL {
    /// Encode bytes as base64url with `+`/`/` substituted and padding removed.
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The base64url alphabet (RFC 4648 section 5), as UTF-8 bytes.
    private static let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    /// Decode an unpadded base64url string, restoring the padding base64 requires.
    ///
    /// Returns nil rather than throwing: every caller here is parsing
    /// attacker-reachable input (a JWT segment) and has a "reject this
    /// response" branch already.
    ///
    /// Input with any byte outside the base64url alphabet is refused before the
    /// substitutions below. Without this check, `+`, `/` and `=` would reach
    /// `Data(base64Encoded:)`, which accepts the standard alphabet and padding.
    public static func decode(_ string: String) -> Data? {
        let inAlphabet = string.utf8.allSatisfy { alphabet.contains($0) }
        guard inAlphabet else { return nil }
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder != 0 {
            // A remainder of 1 is not producible by any valid base64 encoding;
            // Data(base64Encoded:) rejects it, which is what we want.
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }
}
