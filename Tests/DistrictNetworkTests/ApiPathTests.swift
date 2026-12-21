// SPDX-FileCopyrightText: Distronode Corporation
//
// SPDX-License-Identifier: Apache-2.0

@testable import DistrictNetwork
import XCTest

final class ApiPathTests: XCTestCase {
    func testJoinsSegments() {
        XCTAssertEqual(ApiPath.build(["calls", "abc123"]), "/calls/abc123")
        XCTAssertEqual(
            ApiPath.build(["workspaces", "ws_1", "contacts"]),
            "/workspaces/ws_1/contacts"
        )
    }

    func testSingleSegment() {
        XCTAssertEqual(ApiPath.build(["overview"]), "/overview")
    }

    /// The reason this type exists: an id that contains a separator must not be
    /// able to address a different route.
    func testEncodesSeparatorsInsideASegment() {
        XCTAssertEqual(ApiPath.build(["calls", "a/b"]), "/calls/a%2Fb")
        XCTAssertEqual(ApiPath.build(["calls", "../b"]), "/calls/..%2Fb")
        XCTAssertEqual(ApiPath.build(["calls", "a?b#c"]), "/calls/a%3Fb%23c")
        XCTAssertEqual(ApiPath.build(["calls", "a&b=c"]), "/calls/a%26b%3Dc")
    }

    func testKeepsUnreservedCharactersLiteral() {
        XCTAssertEqual(ApiPath.build(["a-b_c.d~e"]), "/a-b_c.d~e")
    }

    func testEncodesNonASCII() {
        XCTAssertEqual(ApiPath.build(["contacts", "café"]), "/contacts/caf%C3%A9")
    }

    /// ⛔ A SEGMENT THAT IS ONLY `.` OR `..` IS REFUSED, THE SAME WAY AN EMPTY ONE IS.
    /// Neither character needs encoding, so the segment would reach the wire as a
    /// dot segment, and any RFC 3986 or WHATWG normaliser on the way removes it:
    /// `calls/../hangup` becomes `/hangup`, a different route.
    func testRejectsDotSegments() {
        for segment in [".", ".."] {
            XCTAssertNil(ApiPath.build([segment]), segment)
            XCTAssertNil(ApiPath.build(["calls", segment]), segment)
            XCTAssertNil(ApiPath.build(["api", "district", "calls", segment, "hangup"]), segment)
            XCTAssertNil(ApiPath.build([segment, "calls"]), segment)
        }
    }

    /// An id that is itself percent-encoded text is not a dot segment: its `%` is
    /// encoded, so `%2e` reaches the server as the literal characters `%2e` and
    /// cannot be decoded back into a `.` by a normaliser.
    func testEncodesPercentEncodedDotsAsLiteralText() {
        XCTAssertEqual(ApiPath.build(["calls", "%2e"]), "/calls/%252e")
        XCTAssertEqual(ApiPath.build(["calls", "%2E%2e"]), "/calls/%252E%252e")
        XCTAssertEqual(ApiPath.build(["calls", "%2e%2e", "hangup"]), "/calls/%252e%252e/hangup")
        XCTAssertEqual(ApiPath.build(["calls", ".%2e"]), "/calls/.%252e")
    }

    /// Only a WHOLE segment of one or two dots is a dot segment; dots inside a
    /// longer segment are ordinary characters and stay literal.
    func testKeepsDotsThatAreNotAWholeSegment() {
        XCTAssertEqual(ApiPath.build(["calls", "..."]), "/calls/...")
        XCTAssertEqual(ApiPath.build(["calls", ".a"]), "/calls/.a")
        XCTAssertEqual(ApiPath.build(["calls", "a."]), "/calls/a.")
        XCTAssertEqual(ApiPath.build(["calls", "a..b"]), "/calls/a..b")
    }

    /// A `/` beside the dots keeps them inside the one segment.
    func testEncodesSeparatorsAroundDots() {
        XCTAssertEqual(ApiPath.build(["calls", "../admin"]), "/calls/..%2Fadmin")
        XCTAssertEqual(ApiPath.build(["calls", "a/../../admin"]), "/calls/a%2F..%2F..%2Fadmin")
        XCTAssertEqual(ApiPath.build(["calls", "./"]), "/calls/.%2F")
        XCTAssertEqual(ApiPath.build(["calls", "/"]), "/calls/%2F")
        XCTAssertEqual(ApiPath.build(["calls", "/..", "hangup"]), "/calls/%2F../hangup")
    }

    /// ⛔ THE ROUTE SHAPE IS THE CONTRACT. For every hostile id, a built path either
    /// does not exist or has exactly one component per segment, and no component
    /// is a dot segment as RFC 3986 or the WHATWG URL parser reads it (the latter
    /// also treats `%2e`, in either case, as a dot).
    func testNoBuiltPathLetsASegmentChangeTheRoute() {
        let hostile = [
            ".", "..", "%2e", "%2E", "%2e%2e", "%2E%2e", ".%2e", "%2e.", "...", "../", "/..",
            "a/../../admin", "/", "//", "", "?", "#", "%2f", "..;", "..\\", "\u{FF0E}\u{FF0E}",
        ]
        for id in hostile {
            guard let path = ApiPath.build(["api", "calls", id, "hangup"]) else { continue }
            let components = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
            XCTAssertEqual(components.count, 4, id)
            XCTAssertEqual(components.first, "api", id)
            XCTAssertEqual(components.last, "hangup", id)
            for component in components {
                let lowered = component.lowercased()
                XCTAssertFalse(
                    [".", "..", "%2e", "%2e%2e", ".%2e", "%2e."].contains(lowered),
                    "\(id) produced the dot segment \(component) in \(path)"
                )
            }
        }
    }

    func testRejectsEmptyInput() {
        XCTAssertNil(ApiPath.build([]))
        XCTAssertNil(ApiPath.build(["calls", ""]))
        XCTAssertNil(ApiPath.build([""]))
    }
}
