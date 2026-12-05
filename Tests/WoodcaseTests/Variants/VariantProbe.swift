//
//  VariantProbe.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The variant probes and Pen's answers to them, written by `scripts/gen-variants-probe`
/// and `scripts/pen-resolved`.
enum VariantProbe {
    static let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    /// The probes Pen answered, by file name without `.pen`.
    static let names = ["selection", "overrides", "imports", "paths", "carry", "place"].map { "variants-\($0)" }

    /// One node as Pen reports it with instances expanded.
    struct Row: Friendly {
        var id: String
        var type: String
        var width: Double
        var height: Double
        var x: Double
        var y: Double
        var fill: String?
    }

    /// A probe's parsed file.
    static func document(_ name: String) throws -> PenDocument {
        try PenParser.parse(Data(contentsOf: fixturesDir.appendingPathComponent("\(name).pen")))
    }

    /// The imported definitions a probe names, read beside it.
    static func definitions(for document: PenDocument) throws -> PenImportedDefinitions {
        var libraries: [String: PenDocument] = [:]
        for path in (document.imports ?? [:]).values {
            libraries[path] = try PenParser.parse(Data(contentsOf: fixturesDir.appendingPathComponent(path)))
        }
        return PenImportResolver.definitions(for: document.imports, libraries: libraries)
    }

    /// A probe expanded as the canvas draws it, imports included.
    static func expanded(_ name: String) throws -> PenDocument {
        let source = try document(name)
        return try definitions(for: source).expand(source, for: .canvas)
    }

    /// Pen's answer for a probe, without the nodes of imported libraries, which Pen
    /// visits and Woodcase never puts on the canvas.
    static func penRows(_ name: String) throws -> [Row] {
        let data = try Data(contentsOf: fixturesDir.appendingPathComponent("\(name).resolved.json"))
        return try JSONDecoder().decode([Row].self, from: data).filter { !$0.id.hasPrefix("L:") }
    }

    /// Woodcase's answer in the same terms and order: every node of the expanded
    /// document, pages in order, each tree in preorder, an instance's root under the
    /// instance's path.
    static func woodcaseRows(_ name: String) throws -> [Row] {
        let document = try expanded(name)
        let rects = PenLayoutEngine.layout(PenVariableResolver.resolve(document))
        var rows: [Row] = []
        var pending: [(node: PenNode, parent: String?)] = document.allPageChildren.reversed().map { ($0, nil) }
        while let (node, parent) = pending.popLast() {
            let rect = try #require(rects[node.id], "no rect for \(node.id)")
            let object = try JSONDecoder().decode(
                [String: AnyCodable].self, from: JSONEncoder().encode(node)
            )
            var fill: String?
            if case let .string(value)? = object["fill"] {
                fill = value
            }
            rows.append(Row(
                id: PenRefExpander.instancePath(ofExpandedID: node.id, parentID: parent) ?? node.id,
                type: node.kind.typeName, width: rect.width, height: rect.height, x: rect.x, y: rect.y, fill: fill
            ))
            pending += node.kind.inlineChildren.reversed().map { ($0, node.id) }
        }
        return rows
    }

    /// A document of one page holding the given nodes, as JSON.
    static func parse(_ nodes: String) throws -> PenDocument {
        try PenParser.parse(Data(#"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes)]}]}"#.utf8))
    }

    /// The expanded canvas node a top-level id of ``parse(_:)`` draws.
    static func drawn(_ id: String, in nodes: String) throws -> PenNode {
        let expanded = try PenRefExpander.expand(parse(nodes), for: .canvas)
        return try #require(expanded.pages[0].children.first { $0.id == id || $0.id.hasPrefix("\(id)/") })
    }
}
