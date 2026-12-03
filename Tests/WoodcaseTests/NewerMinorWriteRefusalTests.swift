//
//  NewerMinorWriteRefusalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A document of a newer minor than the model is read-only: every library writer refuses
/// it and leaves what is on disk alone, while reading still works.
///
/// ``PenFormatVersionPolicyTests`` covers the policy a different major shares; this suite
/// walks the writers.
struct NewerMinorWriteRefusalTests {
    // MARK: - Versions

    /// The first minor past the model's.
    private static let nextMinor = PenFormatVersion(
        major: PenFormatVersion.current.major, minor: PenFormatVersion.current.minor + 1
    )

    /// Newer minors to try: the next one, Pen 2.0's 2.26 while the model is behind it,
    /// and one far ahead.
    private static let versions: [String] = {
        let candidates = [nextMinor.description, "2.26", "2.99"]
        let newer = candidates.filter { PenFormatVersion($0)?.relation() == .newerMinor }
        return newer.enumerated().filter { newer.firstIndex(of: $0.element) == $0.offset }.map(\.element)
    }()

    // MARK: - Fixture

    private struct Scratch {
        let directory: URL

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("NewerMinorWriteRefusalTests-\(UUID().uuidString)")
                .resolvingSymlinksInPath()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        var log: ActivityLog {
            ActivityLog(home: directory.appendingPathComponent("home"))
        }

        /// Writes a one-rectangle document, with old-style metadata and a remote image,
        /// declaring `version`.
        @discardableResult
        func write(_ version: String, named name: String = "design.pen") throws -> URL {
            let url = directory.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try NewerMinorWriteRefusalTests.data(version).write(to: url)
            return url
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private static func data(_ version: String) -> Data {
        Data(#"""
        {"children":[{"id":"rect1","type":"rectangle","name":"Box","width":50,"height":50,
        "metadata":{"type":"woodcase","_role":"button"},
        "fill":{"type":"image","url":"https://images.example.com/a.png","mode":"cover"}}],
        "version":"\#(version)"}
        """#.utf8)
    }

    private static func rename(_ document: EditableDocument) throws {
        var node = try #require(document.nodes["rect1"])
        node.common.name = "Renamed"
        try document.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "rect1", common: node.common)))
    }

    private static func declare(_ version: String) -> EditOperation {
        .setDocumentProperties(EditOperation.SetDocumentProperties(
            properties: [DocumentPropertyCodec.versionKey: .string(version)]
        ))
    }

    /// Expects `body` to throw a refusal declaring `version`, and returns it.
    @discardableResult
    private static func expectRefusal(
        _ version: String,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ body: () async throws -> some Any
    ) async -> PenFormatWriteRefusal? {
        let thrown = await #expect(throws: PenFormatWriteRefusal.self, sourceLocation: sourceLocation) {
            _ = try await body()
        }
        #expect(thrown?.reason == PenFormatVersion(version).map { .formatVersion($0) }, sourceLocation: sourceLocation)
        return thrown
    }

    // MARK: - The message

    @Test("The refusal names both versions and says the file is a newer minor, read-only", arguments: versions)
    func refusalNamesBothVersions(version: String) throws {
        let url = URL(fileURLWithPath: "/tmp/design.pen")
        let description = try PenFormatWriteRefusal(url: url, reason: .formatVersion(#require(PenFormatVersion(version)))).description
        #expect(description.contains("/tmp/design.pen"))
        #expect(description.contains(version))
        #expect(description.contains(PenDocument.currentFormatVersion))
        #expect(description.contains("newer minor version"))
        #expect(!description.contains("different major"))
        #expect(description.contains("read-only"))
    }

    // MARK: - Transactions

    @Test("A write transaction is refused before the body runs", arguments: versions, [WriteEffect.commit, .dryRun])
    func transactionIsRefused(version: String, effect: WriteEffect) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(version)
        var ran = false

        let refusal = await Self.expectRefusal(version) {
            try await PenFileTransaction.run(at: url, identity: "ana", log: scratch.log, effect: effect) { document, _ in
                ran = true
                try Self.rename(document)
            }
        }

        #expect(!ran)
        #expect(refusal?.url == url)
        #expect(try Data(contentsOf: url) == Self.data(version))
        #expect(try ActivityReader(log: scratch.log).read(file: url).events.isEmpty)
    }

    @Test("A body that raises the declared version past the model is refused")
    func bodyCannotRaiseTheVersion() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(PenDocument.currentFormatVersion)

        let refusal = await Self.expectRefusal(Self.nextMinor.description) {
            try await PenFileTransaction.run(at: url, identity: "ana", log: scratch.log) { _, recorder in
                try recorder.apply(Self.declare(Self.nextMinor.description))
            }
        }

        #expect(refusal?.url == url)
        #expect(try Data(contentsOf: url) == Self.data(PenDocument.currentFormatVersion))
    }

    @Test("An app's save over a newer-minor file is refused", arguments: versions)
    func saveOverANewerFileIsRefused(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(version)
        let session = try DocumentSession(
            document: PenParser.parse(contentsOf: url),
            author: Author(name: "ben", peerID: PeerID(rawValue: "peer-ben")), file: url, merger: .threeWay
        )
        let change = try session.submit(.local(LocalEdit(operations: [
            .setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": .string("New")])),
        ])))

        await Self.expectRefusal(version) {
            try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: scratch.log)
        }

        #expect(try Data(contentsOf: url) == Self.data(version))
    }

    @Test("An app's save of a snapshot that declares a newer minor is refused")
    func saveOfANewerSnapshotIsRefused() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(PenDocument.currentFormatVersion)
        let session = try DocumentSession(
            document: PenParser.parse(contentsOf: url),
            author: Author(name: "ben", peerID: PeerID(rawValue: "peer-ben")), file: url, merger: .threeWay
        )
        let change = try session.submit(.local(LocalEdit(operations: [Self.declare(Self.nextMinor.description)])))

        let refusal = await Self.expectRefusal(Self.nextMinor.description) {
            try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: scratch.log)
        }

        #expect(refusal?.url == url)
        #expect(try Data(contentsOf: url) == Self.data(PenDocument.currentFormatVersion))
    }

    @Test("Creating a file from a newer-minor document is refused, and nothing is created", arguments: versions)
    func createIsRefused(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = scratch.directory.appendingPathComponent("new.pen")
        let document = try PenParser.parse(Self.data(version))

        await Self.expectRefusal(version) {
            try await PenFileTransaction.create(at: url, document: document, identity: "ana", log: scratch.log)
        }

        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Moving old-style metadata is refused", arguments: versions)
    func metadataMoveIsRefused(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(version)

        await Self.expectRefusal(version) {
            try await PenFileTransaction.moveOldStyleWoodcaseKeys(at: url, identity: "ana", log: scratch.log)
        }

        #expect(try Data(contentsOf: url) == Self.data(version))
    }

    // MARK: - Migration

    @Test("The migrator refuses a newer minor, naming the file", arguments: versions)
    func migratorIsRefused(version: String) async {
        let url = URL(fileURLWithPath: "/tmp/design.pen")
        let refusal = await Self.expectRefusal(version) {
            try PenFileMigrator.migrate(Self.data(version), from: url)
        }
        #expect(refusal?.url == url)
    }

    @Test("A migrate transaction is refused, forced or not", arguments: versions, [false, true])
    func migrateTransactionIsRefused(version: String, force: Bool) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(version)

        await Self.expectRefusal(version) {
            try await PenFileTransaction.migrate(at: url, identity: "ana", log: scratch.log, rewritingCurrent: force)
        }

        #expect(try Data(contentsOf: url) == Self.data(version))
    }

    // MARK: - Encoding

    @Test("encodeForFile refuses a newer minor and a different major", arguments: versions + ["3.0"])
    func encodeForFileIsRefused(version: String) async throws {
        let document = try PenParser.parse(Self.data(version))
        let refusal = await Self.expectRefusal(version) {
            try PenParser.encodeForFile(document)
        }
        #expect(refusal?.url == nil)
    }

    @Test("The same canonical bytes are still there for printing, declaring the file's version", arguments: versions)
    func canonicalEncodingStillPrints(version: String) throws {
        let document = try PenParser.parse(Self.data(version))
        #expect(try PenParser.parse(PenParser.encodeCanonical(document)).version == version)
        #expect(try PenParser.parse(PenParser.encode(document)).version == version)
    }

    @Test("For a writable document, encodeForFile writes the canonical bytes")
    func writableDocumentEncodes() throws {
        let document = try PenParser.parse(Self.data(PenDocument.currentFormatVersion))
        #expect(try PenParser.encodeForFile(document) == PenParser.encodeCanonical(document))
    }

    // MARK: - Reads

    @Test("A read transaction works", arguments: versions)
    func readingWorks(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(version)

        let outcome = try await PenFileTransaction.read(at: url) { $0.nodes.count }

        #expect(outcome.value == 1)
    }

    @Test("Listing the local files a newer-minor document points at works", arguments: versions)
    func localAssetsStillRead(version: String) throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(version)

        #expect(try PenBundle.localAssets(of: url).isEmpty)
    }

    // MARK: - Bundles

    @Test("Converting a newer-minor file to a bundle is refused, and nothing moves", arguments: versions)
    func convertIsRefused(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let url = try scratch.write(version)

        let refusal = await Self.expectRefusal(version) {
            try await PenBundle.convert(url, identity: "ana")
        }

        #expect(refusal?.url == url)
        #expect(try Data(contentsOf: url) == Self.data(version))
        #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.directory.path) == ["design.pen"])
    }

    @Test("Exporting a newer-minor bundle is refused before the folder is made", arguments: versions)
    func exportIsRefused(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let document = try scratch.write(version, named: "Design.umbra/document.pen")
        let folder = scratch.directory.appendingPathComponent("out")

        let refusal = await Self.expectRefusal(version) {
            try await PenBundle.export(
                document.deletingLastPathComponent(), to: folder, identity: "ana", history: .omitted
            )
        }

        #expect(refusal?.url == document)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(try Data(contentsOf: document) == Self.data(version))
    }

    @Test("Embedding into a newer-minor bundle is refused before anything is downloaded", arguments: versions)
    func embedIsRefused(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let document = try scratch.write(version, named: "Design.umbra/document.pen")
        let bundle = document.deletingLastPathComponent()
        let fetcher = PenBundleEmbedTests.TableFetcher(["https://images.example.com/a.png": Data([1, 2, 3])])

        let refusal = await Self.expectRefusal(version) {
            try await PenBundle.embed(
                bundle, identity: "ana", fetcher: fetcher,
                fonts: GoogleFontResolver(
                    cache: GoogleFontCache(rootDirectory: scratch.directory.appendingPathComponent("fonts-cache")),
                    fetcher: fetcher
                )
            )
        }

        #expect(refusal?.url == document)
        #expect(fetcher.requests.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: bundle.appendingPathComponent("images").path))
        #expect(try Data(contentsOf: document) == Self.data(version))
    }

    @Test("Copying a newer-minor bundle keeps its document byte for byte", arguments: versions)
    func copyKeepsTheBytes(version: String) async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let document = try scratch.write(version, named: "Design.umbra/document.pen")
        let copy = scratch.directory.appendingPathComponent("Copy.umbra")

        try await PenBundle.copy(document.deletingLastPathComponent(), to: copy, history: .omitted)

        #expect(try Data(contentsOf: copy.appendingPathComponent("document.pen")) == Self.data(version))
    }
}
