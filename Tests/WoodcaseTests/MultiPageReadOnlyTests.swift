//
//  MultiPageReadOnlyTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A document of more than one page is written by an app's save, a create, a migration
/// and a write transaction, and refused by the bundle writers, which are not yet audited
/// for pages. Nothing drops a page on the way through.
///
/// A document of one page is written with that page's id and name as they were.
struct MultiPageReadOnlyTests {
    // MARK: - Fixture

    private struct Scratch {
        let directory: URL

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("MultiPageReadOnlyTests-\(UUID().uuidString)")
                .resolvingSymlinksInPath()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        var log: ActivityLog {
            ActivityLog(home: directory.appendingPathComponent("home"))
        }

        @discardableResult
        func write(_ data: Data, named name: String = "design.pen") throws -> URL {
            let url = directory.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: url)
            return url
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private static let twoPages = Data(#"""
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"id":"rect1","type":"rectangle","name":"Box","width":50,"height":50,
       "metadata":{"type":"woodcase","_role":"button"},
       "fill":{"type":"image","url":"https://images.example.com/a.png","mode":"cover"}}]},
     {"type":"page","id":"pgTwo","name":"Parts","metadata":{"type":"x"},"children":[
      {"id":"comp1","type":"frame","name":"Chip","reusable":true,"width":20,"height":20}]}]}
    """#.utf8)

    private static let onePage = Data(#"""
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Home","zzz":1,"children":[
      {"id":"rect1","type":"rectangle","name":"Box","width":50,"height":50}]}]}
    """#.utf8)

    private static func rename(_ document: EditableDocument) throws {
        var node = try #require(document.nodes["rect1"])
        node.common.name = "Renamed"
        try document.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "rect1", common: node.common)))
    }

    private static func author() -> Author {
        Author(name: "ben", peerID: PeerID(rawValue: "peer-ben"))
    }

    @discardableResult
    private static func expectRefusal(
        sourceLocation: SourceLocation = #_sourceLocation,
        _ body: () async throws -> some Any
    ) async -> PenFormatWriteRefusal? {
        let thrown = await #expect(throws: PenFormatWriteRefusal.self, sourceLocation: sourceLocation) {
            _ = try await body()
        }
        #expect(thrown?.reason == .multiplePages(count: 2), sourceLocation: sourceLocation)
        return thrown
    }

    // MARK: - Every writer

    @Test("The refusal names the file, the page count and that it is read-only")
    func message() {
        let url = URL(fileURLWithPath: "/tmp/design.pen")
        let description = PenFormatWriteRefusal(url: url, reason: .multiplePages(count: 2)).description
        #expect(description.contains("/tmp/design.pen"))
        #expect(description.contains("2 pages"))
        #expect(description.contains("read-only"))
    }

    @Test("A write transaction writes a file of two pages, and a dry run writes nothing", arguments: [WriteEffect.commit, .dryRun])
    func transaction(effect: WriteEffect) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let original = try PenParser.encodeCanonical(PenParser.parse(Self.twoPages))
        let url = try scratch.write(original)

        let outcome = try await PenFileTransaction.run(at: url, identity: "ana", log: scratch.log, effect: effect) { _, recorder in
            try recorder.apply(.setProperties(EditOperation.SetProperties(
                nodeID: "rect1", properties: ["common.name": .string("New")]
            )))
        }

        #expect(outcome.wouldWrite)
        var expected = try PenParser.parse(original)
        if effect == .commit {
            expected.pages[0].children[0].common.name = "New"
        }
        #expect(try Data(contentsOf: url) == PenParser.encodeCanonical(expected))
    }

    @Test("An edit that gives a one-page file a second page is written")
    func transactionAddingPage() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.onePage)
        try await PenFileTransaction.run(at: url, identity: "ana", log: scratch.log) { _, recorder in
            try recorder.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New"))))
        }
        let written = try PenParser.parse(contentsOf: url)
        #expect(written.pages.map(\.id) == ["pgOne", "pgNew"])
        #expect(try written.pages[0] == PenParser.parse(Self.onePage).pages[0])
    }

    @Test("Moving old-style metadata rewrites a file of two pages, keeping both")
    func oldStyleKeys() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.twoPages)
        let outcome = try await PenFileTransaction.moveOldStyleWoodcaseKeys(at: url, identity: "ana", log: scratch.log)
        #expect(outcome.value == 1)
        #expect(outcome.didWrite)
        let written = try PenParser.parse(contentsOf: url)
        #expect(try written.pages[1] == PenParser.parse(Self.twoPages).pages[1])
    }

    @Test("A file of several pages with no old-style metadata has nothing to move")
    func nothingToMove() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let original = try PenParser.encodeCanonical(PenDocument(pages: [
            PenPage(id: "pgOne", name: "Home"), PenPage(id: "pgTwo", name: "Parts"),
        ]))
        let url = try scratch.write(original)

        let outcome = try await PenFileTransaction.moveOldStyleWoodcaseKeys(at: url, identity: "ana", log: scratch.log)

        #expect(outcome.value == 0)
        #expect(!outcome.wouldWrite)
        #expect(try Data(contentsOf: url) == original)
    }

    // MARK: - The writers that take pages

    @Test("An app's save over a file that has gained a page merges it, then writes both")
    func saveOverTwoPages() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.onePage)
        let session = try DocumentSession(
            document: PenParser.parse(Self.onePage), author: Self.author(), file: url, merger: .threeWay
        )
        let change = try session.submit(.local(LocalEdit(operations: [
            .setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": .string("New")])),
        ])))
        var grown = try PenParser.parse(Self.onePage)
        grown.pages.append(PenPage(id: "pgTwo", name: "Parts", children: [
            PenNode(id: "comp1", common: PenNodeCommon(), kind: .rectangle(.init())),
        ]))
        try PenParser.encodeCanonical(grown).write(to: url)

        let first = try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: scratch.log)
        guard case let .fileChanged(found, lineage) = first else {
            Issue.record("expected a changed file, got \(first)")
            return
        }
        let merge = try session.submit(.file(found, author: lineage.writer))
        let second = try await PenFileTransaction.save(
            session.snapshot(), changes: [change, merge], to: url, log: scratch.log
        )

        #expect(second == .wrote)
        let written = try PenParser.parse(contentsOf: url)
        #expect(written.pages.map(\.id) == ["pgOne", "pgTwo"])
        #expect(try PenParser.encodeCanonical(PenDocument(version: "2.26", pages: [written.pages[1]]))
            == PenParser.encodeCanonical(PenDocument(version: "2.26", pages: [grown.pages[1]])))
        #expect(written.pages[0].children.first?.common.name == "New")
    }

    @Test("A session over two pages saves, and the page it did not edit keeps its bytes")
    func saveOfTwoPages() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let original = try PenParser.encodeCanonical(PenParser.parse(Self.twoPages))
        let url = try scratch.write(original)
        let session = try DocumentSession(
            document: PenParser.parse(original), author: Self.author(), file: url, merger: .threeWay
        )
        let change = try session.submit(.local(LocalEdit(operations: [
            .setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": .string("New")])),
        ])))

        let outcome = try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: scratch.log)

        #expect(outcome == .wrote)
        var expected = try PenParser.parse(original)
        expected.pages[0].children[0].common.name = "New"
        #expect(try Data(contentsOf: url) == PenParser.encodeCanonical(expected))
    }

    @Test("A file of two pages can be created")
    func create() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = scratch.directory.appendingPathComponent("new.pen")
        let document = try PenParser.parse(Self.twoPages)
        try await PenFileTransaction.create(at: url, document: document, identity: "ana", log: scratch.log)
        #expect(try Data(contentsOf: url) == PenParser.encodeCanonical(document))
    }

    @Test("A file of two pages can be migrated, keeping both")
    func migrate() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.twoPages)
        let expected = try PenParser.encodeCanonical(PenParser.parse(Self.twoPages))
        #expect(try PenFileMigrator.migrate(Self.twoPages, from: url).data == expected)
        let outcome = try await PenFileTransaction.migrate(
            at: url, identity: "ana", log: scratch.log, rewritingCurrent: true
        )
        #expect(outcome.didWrite)
        #expect(try Data(contentsOf: url) == expected)
    }

    @Test("encodeForFile takes two pages: what an app's Save To, Duplicate and autosave call")
    func encodeForFile() throws {
        let document = try PenParser.parse(Self.twoPages)
        #expect(document.writeRefusal() == nil)
        #expect(try PenParser.encodeForFile(document) == PenParser.encodeCanonical(document))
    }

    @Test("Converting, exporting and embedding a two-page document are refused")
    func bundles() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.twoPages)
        await Self.expectRefusal { try await PenBundle.convert(url, identity: "ana") }
        let inBundle = try scratch.write(Self.twoPages, named: "Design.umbra/document.pen")
        let bundle = inBundle.deletingLastPathComponent()
        let folder = scratch.directory.appendingPathComponent("out")
        await Self.expectRefusal {
            try await PenBundle.export(bundle, to: folder, identity: "ana", history: .omitted)
        }
        let fetcher = PenBundleEmbedTests.TableFetcher(["https://images.example.com/a.png": Data([1, 2, 3])])
        await Self.expectRefusal {
            try await PenBundle.embed(
                bundle, identity: "ana", fetcher: fetcher,
                fonts: GoogleFontResolver(
                    cache: GoogleFontCache(rootDirectory: scratch.directory.appendingPathComponent("fonts-cache")),
                    fetcher: fetcher
                )
            )
        }
        #expect(fetcher.requests.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(try Data(contentsOf: url) == Self.twoPages)
        #expect(try Data(contentsOf: inBundle) == Self.twoPages)
    }

    // MARK: - Nothing is dropped on the way through the store

    @Test("The editing store gives back every page it was given, byte for byte")
    func storeCarriesPages() async throws {
        let document = try PenParser.parse(Self.twoPages)
        let expected = try PenParser.encodeCanonical(document)
        let editable = EditableDocument(from: document)
        #expect(editable.pages.map(\.id).last == "pgTwo")
        #expect(try PenParser.encodeCanonical(editable.materialize()) == expected)
        let snapshot = await editable.materializeSnapshot()
        #expect(try PenParser.encodeCanonical(snapshot) == expected)
        try Self.rename(editable)
        #expect(editable.materialize().pages[1] == document.pages[1])
        #expect(editable.materialize().pages[0].name == "Home")
    }

    @Test("A read transaction works, and shows the first page")
    func reading() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.twoPages)
        let outcome = try await PenFileTransaction.read(at: url) { $0.rootIDs(onPage: $0.firstPageID) }
        #expect(outcome.value == ["rect1"])
    }

    @Test("An id on any page, and the page's own, is taken")
    func idsAcrossPages() throws {
        let editable = try EditableDocument(from: PenParser.parse(Self.twoPages))
        for id in ["comp1", "pgOne", "pgTwo"] {
            #expect(editable.idsInUse.contains(id))
            #expect(throws: EditingError.duplicateNodeID(id: id)) {
                try editable.apply(.insertNode(EditOperation.InsertNode(
                    node: PenNode(id: id, common: PenNodeCommon(), kind: .rectangle(.init())), parentID: nil, pageID: nil
                )))
            }
        }
    }

    // MARK: - One page keeps its identity

    @Test("A single-page write keeps the page's id, name and unknown keys")
    func singlePageKeepsIdentity() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.onePage)
        try await PenFileTransaction.run(at: url, identity: "ana", log: scratch.log) { document, _ in
            try Self.rename(document)
        }
        let page = try #require(try PenParser.parse(contentsOf: url).pages.first)
        #expect(page.id == "pgOne")
        #expect(page.name == "Home")
        #expect(page.extras["zzz"] == .int(1))
    }

    @Test("A page's name is part of the document's revision; the migrated default is not")
    func revisionSeesPages() throws {
        let one = try PenParser.parse(Self.onePage)
        var renamed = one
        renamed.pages[0].name = "Start"
        #expect(EditableDocument(from: one).documentRevision != EditableDocument(from: renamed).documentRevision)
        let old = try PenParser.parse(#"{"version":"2.25","children":[]}"#)
        #expect(EditableDocument(from: old).documentRevision == EditableDocument(from: PenDocument(children: [])).documentRevision)
    }
}
