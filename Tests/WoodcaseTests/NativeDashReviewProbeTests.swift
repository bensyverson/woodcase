//
//  NativeDashReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Probes from the review of format 2.26's native `strokeDash` (commit 6710e3a). The
/// disabled ones reproduce open findings.
@MainActor
struct NativeDashReviewProbeTests {
    private static let component = ##"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,
     "children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50,"stroke":"#000000","strokeWidth":2}]}
    """##

    private nonisolated static let nativeRef = #"""
    {"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","x":200,"strokeDash":[6,3]}
    """#

    private nonisolated static func rect(_ dash: String) -> String {
        ##"{"type":"rectangle","id":"Rct01","name":"R","width":10,"height":10,"stroke":"#000000","strokeWidth":1\##(dash)}"##
    }

    private nonisolated static let native = rect(#","strokeDash":[8,4]"#)

    private nonisolated static let inMetadata = rect(#","metadata":{"type":"woodcase","woodcase":{"strokeDash":[8,4]}}"#)

    private func data(_ nodes: String...) -> Data {
        Data(#"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes.joined(separator: ","))]}]}"#.utf8)
    }

    private func document(_ data: Data) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(data))
    }

    private func text(_ document: EditableDocument) throws -> String {
        try PenParser.encodeToString(document.materialize())
    }

    @Test("A diff applies a change of where or what a native dash is", arguments: [
        (native, rect(#","strokeDash":[2,2]"#)),
        (native, rect("")),
        (rect(""), native),
        (inMetadata, native),
        (native, inMetadata),
    ])
    func diffNative(from: String, to: String) throws {
        let ours = try document(data(from))
        let theirs = try document(data(to))
        for operation in DocumentMerge.diff(from: ours, to: theirs) {
            try ours.apply(operation)
        }
        #expect(try text(ours) == text(theirs))
    }

    @Test("A merge takes an external change to a native dash changed locally since the base was read")
    func mergeAfterLocalChange() throws {
        let ours = try document(data(Self.native))
        try ours.apply(.setProperties(.init(nodeID: "Rct01", properties: ["kind.strokeDash": .array([.int(5), .int(5)])])))
        let base = try document(data(Self.rect(#","strokeDash":[5,5]"#)))
        let theirs = try document(data(Self.rect(#","strokeDash":[2,2]"#)))
        let result = DocumentMerge.merge(base: base, ours: ours, theirs: theirs)
        #expect(result.conflicts.isEmpty, "\(result.conflicts)")
        for operation in result.operations {
            try ours.apply(operation)
        }
        #expect(try text(ours) == text(theirs))
    }

    @Test(
        "A local dash that wins over an external removal of the native key stays native",
        .disabled("Issue BDJqIb")
    )
    func mergeKeepsNative() throws {
        let ours = try document(data(Self.native))
        try ours.apply(.setProperties(.init(nodeID: "Rct01", properties: ["kind.strokeDash": .array([.int(5), .int(5)])])))
        let result = try DocumentMerge.merge(
            base: document(data(Self.native)), ours: ours, theirs: document(data(Self.rect("")))
        )
        for operation in result.operations {
            try ours.apply(operation)
        }
        let written = try text(ours)
        #expect(written.contains(#""strokeDash":[5,5]"#))
        #expect(!written.contains("woodcase"))
    }

    @Test("Detaching an alias with a native dash keeps it native, and undo restores the alias")
    func aliasDetach() throws {
        let alias = #"{"type":"ref","id":"Ali01","name":"Alias","ref":"Cmp01","reusable":true,"strokeDash":[6,3]}"#
        let document = try document(data(Self.component, alias))
        let before = try text(document)
        let op = EditOperation.detachRef(.init(refNodeID: "Ali01"))
        let inverse = try document.prepareInverse(of: op)
        try document.apply(op)
        #expect(try text(document).contains(#""strokeDash":[6,3]"#))
        for step in inverse {
            try document.apply(step)
        }
        #expect(try text(document) == before)
        // The mark a detach writes is no way in for a caller.
        #expect(throws: (any Error).self) {
            try BatchApplier.plan(
                .set(BatchOperation.SetOp(target: #require(NodeAddress("Alias")), props: ["extras.strokeDash": true])),
                in: document, tags: [:]
            )
        }
    }

    @Test("An inspector reads a native instance dash as an override of kind.strokeDash")
    func inspectNative() throws {
        let ref = #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","strokeDash":[6,3],"descendants":{"Rec01":{"strokeDash":[2,2]}}}"#
        let document = try document(data(Self.component, ref))
        for address in [ResolvedNodeAddress.node(id: "Ref01"), .instanceDescendant(refID: "Ref01", descendantKey: "Rec01")] {
            let inspection = try #require(document.inspect(address))
            #expect(inspection.overrides.contains { $0.path == "kind.strokeDash" }, "\(inspection.overrides)")
        }
    }

    @Test("Undoing a removal of a native dash after a save restores the native key")
    func undoAfterSave() throws {
        let first = try document(data(Self.native))
        let before = try text(first)
        let op = EditOperation.setProperties(.init(nodeID: "Rct01", properties: ["common.metadata": .null]))
        let inverse = try first.prepareInverse(of: op)
        try first.apply(op)
        let reread = try document(Data(text(first).utf8))
        for step in inverse {
            let data = try JSONEncoder().encode(step)
            try reread.apply(JSONDecoder().decode(EditOperation.self, from: data))
        }
        let after = try text(reread)
        #expect(after == before, "\(after) is not \(before)")
    }

    @Test("A replica joining after a native dash was removed converges with the donor")
    func joinAfterRemoval() throws {
        let donor = try EditableDocument(from: PenParser.parse(data(Self.native)), peerID: PeerID(rawValue: "a"))
        _ = try donor.applyLocal(.setProperties(.init(nodeID: "Rct01", properties: ["common.metadata": .null])))
        let transfer = try #require(donor.stateTransfer())
        let joiner = try EditableDocument(
            joining: JSONDecoder().decode(CRDTStateTransfer.self, from: JSONEncoder().encode(transfer)),
            peerID: PeerID(rawValue: "b")
        )
        let ops = try donor.applyLocal(.setProperties(.init(nodeID: "Rct01", properties: ["kind.strokeDash": .array([.int(1), .int(1)])])))
        joiner.applyRemote(ops)
        let (joined, given) = try (text(joiner), text(donor))
        #expect(joined == given, "\(joined) is not \(given)")
    }

    @Test("Scaling an instance scales its native root dash")
    func scaleNativeRoot() throws {
        let document = try document(data(Self.component, Self.nativeRef))
        let layout = PenLayoutState(document: document.materialize())
        let plan = try EditPlanner.planScale(nodeIDs: ["Ref01"], by: 2, anchor: .topLeft, in: document, layout: layout)
        for operation in plan.operations {
            try document.apply(operation)
        }
        let drawn = try document.expandRef(nodeID: "Ref01").expandedNode.strokeDash?.lengths
        #expect(drawn == [12, 6])
    }

    @Test("Overriding the dash of slot content that writes it natively takes effect")
    func slotContent() throws {
        let host = ##"""
        {"type":"frame","id":"Cmp03","name":"Host","reusable":true,"width":100,"height":100,
         "children":[{"type":"frame","id":"Slt01","name":"Hole","slot":[],"width":50,"height":50}]}
        """##
        let ref = ##"""
        {"type":"ref","id":"Ref03","name":"Filled","ref":"Cmp03","descendants":{"Slt01":{"children":[
          {"type":"rectangle","id":"Fil01","name":"Content","width":10,"height":10,"stroke":"#000000","strokeWidth":1,"strokeDash":[2,2]}]}}}
        """##
        let document = try document(data(host, ref))
        func drawn() throws -> [Double]? {
            let root = try document.expandRef(nodeID: "Ref03").expandedNode
            return root.kind.inlineChildren.first?.kind.inlineChildren.first?.strokeDash?.lengths
        }
        func override(_ props: [String: AnyCodable], unset: [String] = []) throws {
            let target = try #require(NodeAddress("Filled/Hole/Content"))
            let plan = try BatchApplier.plan(
                .override(BatchOperation.OverrideOp(target: target, props: props, unset: unset)), in: document, tags: [:]
            )
            for operation in plan.operations {
                try document.apply(operation)
            }
        }
        try override(["kind.strokeDash": .array([.int(1), .int(4)])])
        let written = try drawn()
        #expect(written == [1, 4])
        try override([:], unset: ["kind.strokeDash"])
        let removed = try drawn()
        #expect(removed == nil)
    }

    @Test(
        "A raw root override of kind.strokeDash on a native instance changes what it draws",
        .disabled("Issue 2bok9W")
    )
    func rawRootOverride() throws {
        let document = try document(data(Self.component, Self.nativeRef))
        try document.apply(.overrideRoot(.init(refNodeID: "Ref01", properties: ["kind.strokeDash": .array([.int(1), .int(4)])])))
        let written = try document.expandRef(nodeID: "Ref01").expandedNode.strokeDash?.lengths
        #expect(written == [1, 4])
        try document.apply(.overrideRoot(.init(refNodeID: "Ref01", properties: [:], unset: ["kind.strokeDash"])))
        let removed = try document.expandRef(nodeID: "Ref01").expandedNode.strokeDash
        #expect(removed == nil)
    }

    @Test(
        "A raw descendant override of kind.strokeDash on a native entry changes what it draws",
        .disabled("Issue 2bok9W")
    )
    func rawDescendantOverride() throws {
        let ref = #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","descendants":{"Rec01":{"strokeDash":[2,2]}}}"#
        let document = try document(data(Self.component, ref))
        try document.apply(.overrideDescendant(.init(
            refNodeID: "Ref01", descendantID: "Rec01", properties: ["kind.strokeDash": .array([.int(1), .int(4)])]
        )))
        let root = try document.expandRef(nodeID: "Ref01").expandedNode
        #expect(root.kind.inlineChildren.first?.strokeDash?.lengths == [1, 4])
    }
}
