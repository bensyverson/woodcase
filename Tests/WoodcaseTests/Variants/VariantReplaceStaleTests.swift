//
//  VariantReplaceStaleTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A replace that leaves a stale variant value as the file holds it passes in plain and
/// collaborative mode alike (leaf Yv4vas); one that newly types a bad value is refused in
/// both.
@MainActor
struct VariantReplaceStaleTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"children":[
     {"type":"rectangle","id":"va","name":"A","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30}]},
    {"type":"frame","id":"Cd01","name":"Card","reusable":true,"children":[{"type":"ref","id":"Nst01","name":"Nest","ref":"set01"}]},
    {"type":"frame","id":"f","name":"F","layout":"none","width":90,"height":90,"children":[
     {"type":"ref","id":"old","name":"Old","ref":"set01","variant":{"s":"gone"}},
     {"type":"ref","id":"inst","name":"Inst","ref":"Cd01","descendants":{"Nst01":{"variant":{"s":"gone"}}}}]}
    """#

    private static func editable(collaborative: Bool) throws -> EditableDocument {
        let document = try VariantFixture.editable(nodes)
        if collaborative {
            try document.makeCollaborative(peerID: PeerID(rawValue: "aaa"))
        }
        return document
    }

    @Test("Replacing a frame with what it holds keeps its stale variant values", arguments: [false, true])
    func unchanged(collaborative: Bool) throws {
        let document = try Self.editable(collaborative: collaborative)
        let same = try document.materializeSubtree(rootID: "f")
        _ = try document.applyLocal(.replaceSubtree(.init(node: same)))
        guard case let .ref(data)? = document.nodes["old"]?.kind else { Issue.record("old is gone"); return }
        #expect(data.variant == ["s": "gone"])
    }

    @Test("Replacing a frame with a new bad variant is refused", arguments: [false, true])
    func typed(collaborative: Bool) throws {
        let document = try Self.editable(collaborative: collaborative)
        var edited = try document.materializeSubtree(rootID: "f")
        guard case var .frame(frame) = edited.kind, case var .ref(data)? = frame.children?.first?.kind else {
            Issue.record("shape")
            return
        }
        data.variant = ["s": "other"]
        frame.children?[0].kind = .ref(data)
        edited.kind = .frame(frame)
        #expect(throws: (any Error).self) {
            _ = try document.applyLocal(.replaceSubtree(.init(node: edited)))
        }
    }
}
