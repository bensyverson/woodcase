//
//  MultiPageReadOnlyTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A document of more than one page is read-only: the editing store still rebuilds a
/// file from one list of roots, so every writer refuses it, and every path that
/// rebuilds a document carries the other pages along rather than dropping them.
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

    @Test("A write transaction is refused before the body runs", arguments: [WriteEffect.commit, .dryRun])
    func transaction(effect: WriteEffect) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.twoPages)
        var ran = false
        let refusal = await Self.expectRefusal {
            try await PenFileTransaction.run(at: url, identity: "ana", log: scratch.log, effect: effect) { _, _ in
                ran = true
            }
        }
        #expect(!ran)
        #expect(refusal?.url == url)
        #expect(try Data(contentsOf: url) == Self.twoPages)
    }

    @Test("An app's save over a file that has gained a page is refused")
    func saveOverTwoPages() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.onePage)
        let session = try DocumentSession(
            document: PenParser.parse(contentsOf: url), author: Self.author(), file: url, merger: .threeWay
        )
        let change = try session.submit(.local(LocalEdit(operations: [
            .setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": .string("New")])),
        ])))
        try Self.twoPages.write(to: url)
        await Self.expectRefusal {
            try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: scratch.log)
        }
        #expect(try Data(contentsOf: url) == Self.twoPages)
    }

    @Test("A session over two pages cannot save, and its snapshot keeps both")
    func saveOfTwoPages() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.onePage)
        let session = try DocumentSession(
            document: PenParser.parse(Self.twoPages), author: Self.author(), file: url, merger: .threeWay
        )
        let snapshot = session.snapshot()
        #expect(snapshot.document.pages.map(\.id) == ["pgOne", "pgTwo"])
        await #expect(throws: PenFormatWriteRefusal.self) {
            try await PenFileTransaction.save(snapshot, changes: [], to: url, log: scratch.log)
        }
        #expect(try Data(contentsOf: url) == Self.onePage)
    }

    @Test("A session that merges in a file that gained a page takes the pages, and cannot drop them")
    func mergeTakesPages() throws {
        let session = try DocumentSession(
            document: PenParser.parse(Self.onePage), author: Self.author(), merger: .threeWay
        )
        _ = try session.submit(.file(PenParser.parse(Self.twoPages), author: nil))
        #expect(session.snapshot().document.pages.map(\.id) == ["pgOne", "pgTwo"])
        #expect(throws: PenFormatWriteRefusal.self) {
            try PenParser.encodeForFile(session.snapshot().document)
        }
    }

    @Test("A merge takes a renamed page, so the next save keeps the name")
    func mergeTakesPageName() throws {
        let session = try DocumentSession(
            document: PenParser.parse(Self.onePage), author: Self.author(), merger: .threeWay
        )
        var renamed = try PenParser.parse(Self.onePage)
        renamed.pages[0].name = "Start"
        _ = try session.submit(.file(renamed, author: nil))
        #expect(session.snapshot().document.pages[0].name == "Start")
    }

    @Test("Creating a file from two pages is refused, and nothing is created")
    func create() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = scratch.directory.appendingPathComponent("new.pen")
        let document = try PenParser.parse(Self.twoPages)
        await Self.expectRefusal {
            try await PenFileTransaction.create(at: url, document: document, identity: "ana", log: scratch.log)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Migrating, forced or not, and moving old-style metadata are refused", arguments: [false, true])
    func migrate(force: Bool) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(Self.twoPages)
        await Self.expectRefusal {
            try await PenFileTransaction.migrate(at: url, identity: "ana", log: scratch.log, rewritingCurrent: force)
        }
        await Self.expectRefusal {
            try await PenFileTransaction.moveOldStyleWoodcaseKeys(at: url, identity: "ana", log: scratch.log)
        }
        await Self.expectRefusal { try PenFileMigrator.migrate(Self.twoPages, from: url) }
        #expect(try Data(contentsOf: url) == Self.twoPages)
    }

    @Test("encodeForFile refuses two pages: what an app's Save To, Duplicate and autosave call")
    func encodeForFile() async throws {
        let document = try PenParser.parse(Self.twoPages)
        await Self.expectRefusal { try PenParser.encodeForFile(document) }
        await Self.expectRefusal { try PenParser.encodeForFile(EditableDocument(from: document).materialize()) }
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
