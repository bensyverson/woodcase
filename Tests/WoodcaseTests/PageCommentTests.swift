//
//  PageCommentTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Comments in a document of several pages: a message lands on the page of what it is
/// about, and the board gathers every page's.
@MainActor
struct PageCommentTests {
    private let document: EditableDocument
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        document = try PageAddressFixture.document()
    }

    private func write(_ write: PenComment.Write) throws -> String {
        try document.apply(write.operation)
        return write.messageID
    }

    @Test("A thread anchored on a later page's node lands on that page, placed among its boards")
    func anchored() throws {
        let anchor = try PenComment.anchor(on: "Parts/Chip/Label", x: 0, y: 0, in: document)
        let id = try write(PenComment.startThread("Too small", anchor: anchor, author: "ana", at: date, in: document))
        #expect(document.pageID(containing: id) == "pgTwo")
        let x = try #require(document.node(id: id)?.common.x?.literalValue)
        #expect(x > 600, "past the rightmost board of its own page")
    }

    @Test("A thread about no node goes to the first page")
    func unanchored() throws {
        let anchor = PenCommentThread.Anchor(node: nil, x: 0, y: 0)
        let id = try write(PenComment.startThread("Hello", anchor: anchor, author: "ana", at: date, in: document))
        #expect(document.pageID(containing: id) == "pgOne")
    }

    @Test("A reply lands on its thread's page, and the board gathers across pages")
    func reply() throws {
        let anchor = try PenComment.anchor(on: "Parts/Hero", x: 0, y: 0, in: document)
        let first = try write(PenComment.startThread("Why?", anchor: anchor, author: "ana", at: date, in: document))
        let second = try write(PenComment.reply("Because.", to: first, author: "ben", at: date + 60, in: document))
        #expect(document.pageID(containing: second) == "pgTwo")
        let board = try PenNoteBoard(document: document)
        #expect(board.threads.map(\.id) == [first])
        #expect(board.threads.first?.messages.map(\.id) == [first, second])
        let refusal = #expect(throws: PenComment.WriteError.self) { try PenComment.threadID(of: "nope1", in: document) }
        guard case let .notAComment(_, threads)? = refusal else {
            Issue.record("\(String(describing: refusal))")
            return
        }
        #expect(threads == [first])
    }
}
