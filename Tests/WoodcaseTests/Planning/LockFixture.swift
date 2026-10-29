//
//  LockFixture.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// A small document for the lock rule's tests: `Fixtures/locked.pen`.
///
/// `Board` is a free frame holding `Card` (a locked free frame holding `Title`), `Loose`,
/// `Badge` (a locked instance of `Component`) and `Chip` (an unlocked one). `Component`
/// holds `Dot`; `Spare` sits at the root.
enum LockFixture {
    /// The fixture file, which the CLI's and the script host's tests copy too.
    static var url: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/locked.pen")
    }

    /// A fresh copy of the fixture.
    static func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(contentsOf: url))
    }

    /// The refusal a plan throws, or `nil` if it plans.
    static func refusal(_ intent: EditIntent, at raw: String, in document: EditableDocument) -> EditRefusal? {
        do {
            _ = try EditPlanner.plan(intent, at: NodeAddress(raw)!, in: document)
            return nil
        } catch {
            return error
        }
    }

    /// The refusal a throwing planner call raises, or `nil` if it plans.
    static func refusal(_ body: () throws(EditRefusal) -> Void) -> EditRefusal? {
        do {
            try body()
            return nil
        } catch {
            return error
        }
    }
}
