//
//  PenNestingRefusalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A page adds two levels of JSON nesting, so the deepest pageless files read but
/// migrate into more nesting than a JSON file can be written with. Writing one fails,
/// saying why, before anything reaches the disk.
struct PenNestingRefusalTests {
    /// A pageless 2.25 file of `depth` frames, each inside the last.
    private func pageless(depth: Int) -> Data {
        let open = (1 ... depth).map { #"{"type":"frame","id":"f\#($0)","children":["# }.joined()
        let close = String(repeating: "]}", count: depth)
        return Data((#"{"version":"2.25","children":["# + open + close + "]}").utf8)
    }

    /// Runs `body` on a thread with room for `JSONEncoder` to recurse as deep as these
    /// trees go: a test task's 512 KiB is not enough.
    private func onLargeStack<Value: Sendable>(
        _ body: @escaping @Sendable () throws -> Value
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            let thread = Thread { continuation.resume(with: Result { try body() }) }
            thread.stackSize = 64 << 20
            thread.start()
        }
    }

    /// What writing the migration of a file `depth` frames deep throws: the type and the
    /// message only, since the thrown value itself is too deep to print on a test task.
    private func refusal(depth: Int) async throws -> String? {
        let data = pageless(depth: depth)
        return try await onLargeStack {
            do {
                _ = try PenFileMigrator.migrate(data)
                return nil
            } catch let refusal as PenNestingRefusal {
                return refusal.description
            }
        }
    }

    @Test("The deepest tree that can be written in a page is written and read back")
    func fits() async throws {
        let data = pageless(depth: 253)
        let pages = try await onLargeStack {
            try PenParser.parse(PenFileMigrator.migrate(data).data).pages.count
        }
        #expect(pages == 1)
    }

    @Test("A deeper tree reads, and writing it is refused", arguments: [254, 255])
    func refuses(depth: Int) async throws {
        #expect(try PenParser.parse(pageless(depth: depth)).pages.count == 1)
        let said = try await refusal(depth: depth)
        #expect(said?.contains("nested") == true)
    }
}
