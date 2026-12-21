// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Builds request paths from a list of SEGMENTS rather than from an
/// interpolated string.
///
/// ⛔ SEGMENT LIST, NEVER STRING INTERPOLATION. The Kotlin client
/// (`HttpDistrictApi.kt`) carries the same rule for the same reason: an id
/// interpolated into a path is percent-encoded as a whole path, so a value
/// containing `/` or `..` silently addresses a different endpoint. Every
/// segment here is encoded individually, and an empty or dot segment is a
/// programming error rather than a collapsed path.
public enum ApiPath {
    /// Join segments into an absolute path, percent-encoding each one.
    /// Returns nil if any segment is empty (which would produce `//` and
    /// address a different route) or is exactly `.` or `..` (a dot segment).
    ///
    /// ⛔ A DOT SEGMENT IS REFUSED, NOT ENCODED. `.` is unreserved, so it reaches
    /// the wire literally, and any RFC 3986 or WHATWG normaliser on the way removes
    /// the segment: `calls/../hangup` is routed as `/hangup`. Encoding it as `%2E`
    /// does not help, because RFC 3986 decodes unreserved characters before
    /// removing dot segments and the WHATWG parser reads `%2e` as a dot. No real id
    /// is a dot segment, so nil (nothing is sent) is the only safe answer.
    public static func build(_ segments: [String]) -> String? {
        guard !segments.isEmpty else { return nil }
        var encoded: [String] = []
        encoded.reserveCapacity(segments.count)
        for segment in segments {
            guard !segment.isEmpty, segment != ".", segment != ".." else { return nil }
            // ⚠️ THE FORCE IS SAFE: percent-encoding fails only on invalid Unicode, which
            // a Swift `String` cannot hold, so no input reaches a nil here.
            encoded.append(segment.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed)!)
        }
        return "/" + encoded.joined(separator: "/")
    }

    /// ⚠️ `.urlPathAllowed` is NOT usable here: it permits `/`, which is
    /// exactly the character a single segment must not be allowed to smuggle
    /// through. Sub-delims are also dropped so a segment cannot open a query
    /// or a fragment.
    private static let pathSegmentAllowed: CharacterSet = {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return allowed
    }()
}
