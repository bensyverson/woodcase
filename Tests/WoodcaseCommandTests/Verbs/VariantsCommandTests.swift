//
//  VariantsCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase

/// Variants through the binary: an agent makes a two-axis set, extends it, switches an
/// instance and reads it back, with nothing but `woodcase`.
@Suite("Variants through the command line")
struct VariantsCommandTests {
    private struct Scratch {
        let fixture: CommandFixture
        let file: URL

        init() throws {
            fixture = try CommandFixture(fixture: "batch.pen")
            file = fixture.root.appendingPathComponent("buttons.pen")
            try run(["new", "FILE"])
        }

        @discardableResult
        func run(_ command: [String], expecting status: Int32 = 0) throws -> CommandRun {
            let reads = ["tree", "get", "lint", "components", "schema", "shot"].contains(command.first)
            let run = try fixture.run(command.map { $0 == "FILE" ? file.path : $0 } + (reads ? [] : ["--as", "ana"]))
            #expect(run.status == status, "\(command.joined(separator: " ")): \(run.stderr)\(run.stdout)")
            return run
        }

        /// A subtree written to a file beside the document, for `-F`.
        func subtree(_ json: String) throws -> String {
            let url = fixture.root.appendingPathComponent("\(UUID().uuidString).json")
            try Data(json.utf8).write(to: url)
            return url.path
        }

        /// The settled size of one row of the expanded tree.
        func size(of address: String) throws -> String {
            let run = try run(["tree", "FILE", address, "--expand", "--props", "kind.fills"])
            return run.stdout
        }
    }

    private static let set = #"""
    {"id":"btn","type":"variants","name":"Button","reusable":{"size":["small","large"],"tone":["red","blue"]},"gap":10,
     "children":[
      {"id":"sr","type":"frame","name":"SmallRed","reusable":{"size":"small","tone":"red"},"width":40,"height":20,"fill":"#FF0000"},
      {"id":"lr","type":"frame","name":"LargeRed","reusable":{"size":"large","tone":"red"},"width":80,"height":32,"fill":"#AA0000"}]}
    """#

    @Test("An agent builds a two-axis set and switches an instance using only the CLI")
    func buildAndSwitch() throws {
        let scratch = try Scratch()
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(Self.set)])
        // Extending the set: two more variants, then a third size and its variant.
        try scratch.run(["add", "FILE", "Button", "-F", scratch.subtree(
            ##"{"id":"sb","type":"frame","name":"SmallBlue","reusable":{"size":"small","tone":"blue"},"width":42,"height":22,"fill":"#0000FF"}"##
        )])
        try scratch.run(["add", "FILE", "Button", "-F", scratch.subtree(
            ##"{"id":"lb","type":"frame","name":"LargeBlue","reusable":{"size":"large","tone":"blue"},"width":82,"height":34,"fill":"#0000AA"}"##
        )])
        try scratch.run(["set", "FILE", "Button", #"common.reusable={"size":["small","large","huge"],"tone":["red","blue"]}"#])
        try scratch.run(["cp", "FILE", "LargeRed", "Button", "common.name=HugeRed"])
        try scratch.run(["set", "FILE", "HugeRed", #"common.reusable={"size":"huge","tone":"red"}"#, "kind.width=120"])

        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(
            #"{"id":"ins","type":"ref","name":"Primary","ref":"btn","x":0,"y":200}"#
        )])
        #expect(try scratch.size(of: "Primary").contains("40×20"))
        try scratch.run(["set", "FILE", "Primary", #"kind.variant={"size":"large","tone":"blue"}"#])
        #expect(try scratch.size(of: "Primary").contains("82×34"))
        try scratch.run(["set", "FILE", "Primary", #"kind.variant={"size":"huge"}"#])
        #expect(try scratch.size(of: "Primary").contains("120×32"))

        let listing = try scratch.run(["components", "FILE"]).stdout
        #expect(listing.contains("Button  btn  variants  size=small|large|huge tone=red|blue  1 instance"))
        #expect(listing.contains("  Button/LargeBlue  lb  variant  size=large tone=blue"))
        #expect(listing.contains("docrev "))
        try scratch.run(["lint", "FILE"])

        let json = try scratch.run(["components", "FILE", "--json"]).stdout
        let object = try JSONDecoder().decode([String: AnyCodable].self, from: Data(json.utf8))
        #expect(object["components"] != nil)
        #expect(object["documentRevision"] != nil)

        let written = try PenParser.parse(Data(contentsOf: scratch.file))
        #expect(written.pages[0].children.first { $0.id == "btn" }?.isVariantSet == true)
    }

    @Test("A value the set does not declare is refused, naming what it does")
    func refusal() throws {
        let scratch = try Scratch()
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(Self.set)])
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(
            #"{"id":"ins","type":"ref","name":"Primary","ref":"btn","x":0,"y":200}"#
        )])
        let run = try scratch.run(["set", "FILE", "Primary", #"kind.variant={"size":"giant"}"#], expecting: 2)
        #expect(run.stderr.contains("size=giant"))
        #expect(run.stderr.contains("size: small, large"))
        let loose = try scratch.run(["set", "FILE", "SmallRed", #"common.reusable={"shade":"x"}"#], expecting: 2)
        #expect(loose.stderr.contains("tone: red, blue"))
    }

    @Test("An override of a nested instance's variant, as `schema ref` prints it, is checked")
    func nestedOverride() throws {
        let scratch = try Scratch()
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(Self.set)])
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(
            #"{"id":"card","type":"frame","name":"Card","reusable":true,"x":0,"y":300,"children":[{"id":"use","type":"ref","name":"Button","ref":"btn"}]}"#
        )])
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(
            #"{"id":"ins","type":"ref","name":"Primary","ref":"card","x":0,"y":500}"#
        )])
        #expect(try scratch.run(["schema", "ref"]).stdout.contains(#"override f.pen Card/Button 'variant={"size":"large"}'"#))
        try scratch.run(["override", "FILE", "Primary/Button", #"variant={"size":"large"}"#])
        let run = try scratch.run(["override", "FILE", "Primary/Button", #"variant={"size":"giant"}"#], expecting: 2)
        #expect(run.stderr.contains("size=giant"))
        #expect(run.stderr.contains("size: small, large"))
    }

    @Test("lint reports a variant nothing draws")
    func lint() throws {
        let scratch = try Scratch()
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(Self.set)])
        try scratch.run(["add", "FILE", "Button", "-F", scratch.subtree(
            #"{"id":"again","type":"frame","name":"Again","reusable":{"size":"small","tone":"red"},"width":1,"height":1}"#
        )])
        let run = try scratch.run(["lint", "FILE"], expecting: 1)
        #expect(run.stdout.contains("variant-shadowed"))
    }

    @Test("schema explains how a set and its variants are written")
    func schema() throws {
        let scratch = try Scratch()
        let variants = try scratch.run(["schema", "variants"]).stdout
        #expect(variants.contains("common.reusable"))
        #expect(variants.contains("{axis: [value, …]}"))
        let ref = try scratch.run(["schema", "ref"]).stdout
        #expect(ref.contains("axis left out takes its first value"))
    }

    @Test("shot with no node marks sets as component definitions")
    func shotListing() throws {
        let scratch = try Scratch()
        try scratch.run(["add", "FILE", "document", "-F", scratch.subtree(Self.set)])
        let out = scratch.fixture.root.appendingPathComponent("out.png").path
        let run = try scratch.run(["shot", "FILE", "--out", out], expecting: 2)
        #expect(run.stderr.contains("Button  btn  (component definition)"))
    }
}
