//
//  PenBundlePagesTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Convert, embed and export walk every page of a document: an asset only page two draws
/// is copied, downloaded or exported with the rest, and page two keeps its id and name.
struct PenBundlePagesTests {
    private static let remote = "https://images.example.com/two.png"

    private static func twoPages(second: String) -> String {
        """
        {"version":"\(PenDocument.currentFormatVersion)","children":[
         {"type":"page","id":"pgOne","name":"Home","children":[
          {"type":"rectangle","id":"r1","width":10,"height":10,
           "fill":{"type":"image","url":"./images/one.png","mode":"cover"}}]},
         {"type":"page","id":"pgTwo","name":"Parts","children":[
          {"type":"rectangle","id":"r2","width":10,"height":10,
           "fill":{"type":"image","url":"\(second)","mode":"cover"}}]}]}
        """
    }

    private struct Scratch {
        let root: URL

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("PenBundlePagesTests-\(UUID().uuidString)")
                .resolvingSymlinksInPath()
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }

        /// A folder holding `document.pen` and the two local images, as a file's folder
        /// or a bundle's.
        func folder(_ name: String, document: String) throws -> URL {
            let folder = root.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(
                at: folder.appendingPathComponent("images"), withIntermediateDirectories: true
            )
            try Data(document.utf8).write(to: folder.appendingPathComponent(name.hasSuffix(".umbra") ? "document.pen" : "Design.pen"))
            for image in ["one", "two"] {
                try Data([1, 2, 3]).write(to: folder.appendingPathComponent("images/\(image).png"))
            }
            return folder
        }

        func remove() {
            try? FileManager.default.removeItem(at: root)
        }
    }

    private static func pages(of bundle: URL) throws -> [String] {
        try PenParser.parse(contentsOf: bundle).pages.map { "\($0.id):\($0.name ?? "")" }
    }

    @Test("convert copies the image only page two draws, and keeps both pages")
    func convert() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let folder = try scratch.folder("src", document: Self.twoPages(second: "./images/two.png"))
        let bundle = scratch.root.appendingPathComponent("Out.umbra")

        let report = try await PenBundle.convert(folder.appendingPathComponent("Design.pen"), to: bundle, identity: "ana")

        #expect(report.copied == 2)
        #expect(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("images/two.png").path))
        #expect(try Self.pages(of: bundle) == ["pgOne:Home", "pgTwo:Parts"])
    }

    @Test("export gathers the image only page two draws, and keeps both pages")
    func export() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let bundle = try scratch.folder("Design.umbra", document: Self.twoPages(second: "./images/two.png"))
        let out = scratch.root.appendingPathComponent("out")

        let report = try await PenBundle.export(bundle, to: out, identity: "ana", history: .omitted)

        #expect(report.copied == 2)
        #expect(FileManager.default.fileExists(atPath: out.appendingPathComponent("images/two.png").path))
        #expect(try Self.pages(of: out.appendingPathComponent("Design.pen")) == ["pgOne:Home", "pgTwo:Parts"])
    }

    @Test("embed downloads the image only page two draws, rewrites it there and leaves page one")
    func embed() async throws {
        let scratch = try Scratch()
        defer { scratch.remove() }
        let bundle = try scratch.folder("Design.umbra", document: Self.twoPages(second: Self.remote))
        let fetcher = PenBundleEmbedTests.TableFetcher([Self.remote: Data([9, 9, 9])])
        let fonts = GoogleFontResolver(
            cache: GoogleFontCache(rootDirectory: scratch.root.appendingPathComponent("font-cache")), fetcher: fetcher
        )

        let report = try await PenBundle.embed(bundle, identity: "ana", fetcher: fetcher, fonts: fonts)

        #expect(report.copied == 1)
        let document = try PenParser.parse(contentsOf: bundle)
        let references = try PenAssetReferences.collect(from: document).map(\.value)
        #expect(!references.contains(Self.remote))
        #expect(references.contains("./images/one.png"))
        #expect(references.count == 2)
        #expect(try Self.pages(of: bundle) == ["pgOne:Home", "pgTwo:Parts"])
    }
}
