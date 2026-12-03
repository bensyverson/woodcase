//
//  PageFeedTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// How ``ActivityChangeSummary`` reads the rows of the page operations.
@MainActor
struct PageFeedTests {
    private static func changes(_ operation: EditOperation) throws -> [ActivityChangeSummary.Change] {
        let document = try EditableDocument(from: PageProofFixture.document())
        let recorder = ActivityRecorder(
            document: document, file: URL(fileURLWithPath: "/tmp/feed.pen"), identity: "ana", batch: "b1"
        )
        let event = try recorder.apply(operation)
        let row = try JSONDecoder().decode(ActivityEvent.self, from: JSONEncoder().encode(event))
        return ActivityChangeSummary(row).changes
    }

    @Test("An added page reads as added, where it went")
    func added() throws {
        let changes = try Self.changes(.insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New"), index: 1)))
        #expect(changes.map(\.line) == [#"New  added page "New" in the document at 1"#])
        #expect(changes.map(\.node) == ["pgNew"])
    }

    @Test("A removed page reads as removed, with the page it was")
    func removed() throws {
        let changes = try Self.changes(.deletePage(EditOperation.DeletePage(pageID: "pgSix")))
        #expect(changes.map(\.line) == [#"Other  removed page "Other" from the document at 2"#])
    }

    @Test("A detaching page delete is one line, the page's")
    func detachingDelete() throws {
        let changes = try Self.changes(.deletePage(EditOperation.DeletePage(pageID: "pgTwo", instances: .detach)))
        #expect(changes.map(\.line) == [#"Parts  removed page "Parts" from the document at 1"#])
        guard case let .dictionary(old) = changes.first?.old, case let .array(boards) = old["children"] else {
            Issue.record("the removed page is not in the change")
            return
        }
        #expect(boards.count == 4)
    }

    @Test("A moved page reads as moved from its old position to its new one")
    func moved() throws {
        let changes = try Self.changes(.movePage(EditOperation.MovePage(pageID: "pgSix", index: 0)))
        #expect(changes.map(\.line) == ["Other  moved from the document at 2 to the document at 0"])
    }

    @Test("A renamed page reads as its name, old and new, and nothing else")
    func renamed() throws {
        let extras = PenExtras(["metadata": .dictionary(["type": .string("x")])])
        let changes = try Self.changes(.updatePage(EditOperation.UpdatePage(pageID: "pgTwo", name: "Library", extras: extras)))
        #expect(changes.map(\.key) == ["name"])
        #expect(changes.map(\.old) == [.string("Parts")])
        #expect(changes.map(\.new) == [.string("Library")])
        #expect(changes.first?.line.hasSuffix(#"name: "Parts" → "Library""#) == true, "\(changes.map(\.line))")
    }

    @Test("A board moved to another page names that page")
    func movedAcrossPages() throws {
        let changes = try Self.changes(.moveNode(EditOperation.MoveNode(nodeID: "rect1", index: 0, pageID: "pgSix")))
        #expect(changes.map(\.line) == ["Other/#rect1  moved from pgOne at 0 to Other at 0"])
    }

    @Test("A board reordered on its page reads as before")
    func reordered() throws {
        let changes = try Self.changes(.moveNode(EditOperation.MoveNode(nodeID: "hol01", index: 0, pageID: nil)))
        #expect(changes.map(\.line) == ["#hol01  moved from the document at 2 to the document at 0"])
    }
}
