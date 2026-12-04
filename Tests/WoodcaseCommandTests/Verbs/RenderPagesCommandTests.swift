//
//  RenderPagesCommandTests.swift
//  WoodcaseCommandTests
//

import CoreGraphics
import Foundation
import Testing
@testable import WoodcaseCommandCore

/// `render` and `shot` over a document of several pages: every board of every page is
/// written, each under a name of its own, and a one-page document keeps its names.
@Suite("Render and shot over pages")
struct RenderPagesCommandTests {
    /// Four pages whose board names repeat within a page, across pages, across pages of
    /// one name and across a difference of case only; the last page has no name.
    private static let json = #"""
    {"version":"2.26","children":[
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"redA1","name":"Card","width":20,"height":20,"fill":"#ff0000"},
     {"type":"frame","id":"grnA2","name":"Other","x":40,"width":20,"height":20}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"bluB1","name":"Card","width":30,"height":30,"fill":"#0000ff"},
     {"type":"frame","id":"bluB2","name":"Card","x":40,"width":30,"height":30}]},
    {"type":"page","id":"pgSix","name":"Parts","children":[
     {"type":"frame","id":"bluB4","name":"Card","width":30,"height":30}]},
    {"type":"page","id":"pgLow","name":"home","children":[
     {"type":"frame","id":"lowr1","name":"card","width":10,"height":10}]},
    {"type":"page","id":"pgNil","children":[
     {"type":"frame","id":"anon1","width":10,"height":10}]}]}
    """#

    private static func fixture() throws -> (CommandFixture, URL) {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let file = fixture.root.appendingPathComponent("design.pen")
        try Data(json.utf8).write(to: file)
        return (fixture, file)
    }

    private static func files(in directory: URL) throws -> Set<String> {
        try Set(FileManager.default.contentsOfDirectory(atPath: directory.path))
    }

    @Test("Render writes every board of every page under a name of its own")
    func rendersEveryPage() throws {
        let (fixture, file) = try Self.fixture()
        let out = fixture.root.appendingPathComponent("out", isDirectory: true)
        let run = try fixture.run("render", file.path, "--output-dir", out.path)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("Rendered 7 file(s)"))
        #expect(try Self.files(in: out) == [
            "design-Home-Card-redA1@2x.png", "design-Home-Other@2x.png",
            "design-Parts-Card-bluB1@2x.png", "design-Parts-Card-bluB2@2x.png",
            "design-Parts-Card-bluB4@2x.png", "design-home-card-lowr1@2x.png",
            "design-pgNil-anon1@2x.png",
        ])
    }

    @Test("Render names a file of one board per page by page, so no board overwrites another")
    func oneBoardPerPage() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let file = fixture.root.appendingPathComponent("design.pen")
        try Data(#"""
        {"version":"2.26","children":[
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"redA1","name":"Card","width":20,"height":20,"fill":"#ff0000"}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"frame","id":"bluB1","name":"Card","width":30,"height":30,"fill":"#0000ff"}]}]}
        """#.utf8).write(to: file)
        let out = fixture.root.appendingPathComponent("out", isDirectory: true)
        let run = try fixture.run("render", file.path, "--output-dir", out.path)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(try Self.files(in: out) == ["design-Home-Card@2x.png", "design-Parts-Card@2x.png"])
    }

    @Test("Render to PDF holds a sheet for every board of every page")
    func rendersEveryPageToPDF() throws {
        let (fixture, file) = try Self.fixture()
        let out = fixture.root.appendingPathComponent("out", isDirectory: true)
        let run = try fixture.run("render", file.path, "--format", "pdf", "--output-dir", out.path)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(try Self.files(in: out) == ["design.pdf"])
        let pdf = try #require(CGPDFDocument(out.appendingPathComponent("design.pdf") as CFURL))
        #expect(pdf.numberOfPages == 7)
    }

    @Test("A generated name that another board's own name takes is numbered")
    func namesNeverCollide() {
        let names = OutputNamer.pagedFilenames(
            baseName: "d",
            boards: [
                OutputNamer.PagedBoard(page: "P", name: "A", id: "x1"),
                OutputNamer.PagedBoard(page: "P", name: "A", id: "x2"),
                OutputNamer.PagedBoard(page: "P", name: "A-x1", id: "x3"),
                OutputNamer.PagedBoard(page: "P-A", name: "x2", id: "x4"),
                OutputNamer.PagedBoard(page: "q/r", name: nil, id: "x5"),
            ],
            scale: 1
        )
        #expect(Set(names.map { $0.lowercased() }).count == names.count)
        // `x3` and `x4` alone claim their names, so they keep them.
        #expect(names == ["d-P-A-x1-2.png", "d-P-A-x2-2.png", "d-P-A-x1.png", "d-P-A-x2.png", "d-q-r-x5.png"])
    }

    /// Names the default macOS volume takes for one file, though lowercasing them does
    /// not make them equal.
    @Test("Names that differ only by case folding are told apart", arguments: [
        ("straße", "STRASSE"), ("οδος", "ΟΔΟΣ"), ("ﬁle", "FILE"),
    ])
    func caseFoldedNamesNeverShareAFile(first: String, second: String) {
        let names = OutputNamer.pagedFilenames(
            baseName: "d",
            boards: [
                OutputNamer.PagedBoard(page: "P", name: first, id: "x1"),
                OutputNamer.PagedBoard(page: "P", name: second, id: "x2"),
            ],
            scale: 1
        )
        #expect(names == ["d-P-\(first)-x1.png", "d-P-\(second)-x2.png"])
    }

    @Test("Shot draws a board of a later page by its id")
    func shotLaterPage() throws {
        let (fixture, file) = try Self.fixture()
        let out = fixture.root.appendingPathComponent("shot.png")
        let run = try fixture.run("shot", file.path, "bluB1", "--out", out.path, "--scale", "1", "--json")

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("\"bluB1\""))
        #expect(FileManager.default.fileExists(atPath: out.path))
    }

    @Test("Shot with no node lists the boards of every page, by page")
    func shotListsEveryPage() throws {
        let (fixture, file) = try Self.fixture()
        let run = try fixture.run("shot", file.path, "--out", fixture.root.appendingPathComponent("s.png").path)

        #expect(run.status != 0)
        #expect(run.stderr.contains("Page Home (pgOne)"))
        #expect(run.stderr.contains("Page Parts (pgTwo)"))
        #expect(run.stderr.contains("bluB4"))
        #expect(run.stderr.contains("anon1"))
    }
}
