//
//  FigmaPagesPasteProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probe: pasting each Figma page clip in order must leave a later page's instance
/// pointing at a component an earlier page carried.
struct FigmaPagesPasteProbeTests {
    private typealias Fixtures = FigmaImportFixtures

    @Test("a later page's instance resolves to the definition an earlier page's paste carried", .disabled("to file: F1 paste re-ids the carried definition, so a later page's instance dangles"))
    func laterPageResolves() throws {
        func instance(_ name: String, id: UInt32, parent: KiwiValue) -> KiwiRecord {
            Fixtures.nodeChange("INSTANCE", name: name, id: id, parent: parent, extra: [
                "symbolData": .message(KiwiRecord(typeName: "SymbolData", fields: ["symbolID": Fixtures.guid(1, 70)])),
            ])
        }
        let result = try FigmaImporter().clip(from: Fixtures.message([
            Fixtures.nodeChange(
                "CANVAS", name: "Internal Only Canvas", id: 30, parent: Fixtures.guid(0, 0), position: "#",
                extra: ["internalOnly": .bool(true)]
            ),
            Fixtures.nodeChange("SYMBOL", name: "Chip", id: 70, parent: Fixtures.guid(1, 30)),
            instance("OnOne", id: 71, parent: Fixtures.guid(0, 1)),
            Fixtures.nodeChange("CANVAS", name: "Second", id: 20, parent: Fixtures.guid(0, 0), position: "\""),
            instance("OnTwo", id: 72, parent: Fixtures.guid(1, 20)),
        ]))
        let document = try PasteFixture.document(#"""
        {"version":"2.26","children":[
         {"type":"page","id":"pgOne","name":"A","children":[]},
         {"type":"page","id":"pgTwo","name":"B","children":[]}]}
        """#)
        for (page, id) in zip(result.pages, ["pgOne", "pgTwo"]) {
            try PasteFixture.apply(page.clip.plan(into: document, at: .inPlace, onPage: id), to: document)
        }
        var dangling: [String] = []
        for node in document.nodes.values {
            guard case let .ref(data) = node.kind, document.nodes[data.ref] == nil else { continue }
            dangling.append("\(node.id)->\(data.ref)")
        }
        #expect(dangling.isEmpty, "dangling refs: \(dangling)")
    }
}
