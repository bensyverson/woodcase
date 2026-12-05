//
//  NativeDashUpgradeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A dash is written in format 2.26's native `strokeDash`, wherever it is held: on a node,
/// a `ref`'s root, a `descendants` entry, and in the nodes an instance writes itself. One a
/// file keeps in `metadata.woodcase.strokeDash` is still read, and the next write moves it
/// (Ben's ruling, 2026-12-02).
@MainActor
struct NativeDashUpgradeTests {
    private static let component = #"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"strokeWidth":2,"children":[
     {"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50},
     {"type":"frame","id":"Slt01","name":"Hole","slot":[],"width":50,"height":50}]}
    """#

    private static func meta(_ keys: String) -> String {
        #""metadata":{"type":"woodcase","woodcase":{\#(keys)}}"#
    }

    private func data(_ nodes: String...) -> Data {
        Data(#"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes.joined(separator: ","))]}]}"#.utf8)
    }

    private func editable(_ nodes: String..., peer: String? = nil) throws -> EditableDocument {
        let parsed = try PenParser.parse(data(nodes.joined(separator: ",")))
        guard let peer else { return EditableDocument(from: parsed) }
        return EditableDocument(from: parsed, peerID: PeerID(rawValue: peer))
    }

    private func json(_ data: Data) throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: data)
    }

    /// The page's nodes as a file write spells them.
    private func written(_ document: PenDocument) throws -> [AnyCodable] {
        let root = try json(PenParser.encodeForFile(document))
        guard case let .dictionary(object) = root, case let .array(pages)? = object["children"],
              case let .dictionary(page)? = pages.first, case let .array(nodes)? = page["children"]
        else { throw CocoaError(.coderReadCorrupt) }
        return nodes
    }

    private func written(_ document: EditableDocument) throws -> [AnyCodable] {
        try written(document.materialize())
    }

    private func nodes(_ list: String...) throws -> [AnyCodable] {
        try list.map { try json(Data($0.utf8)) }
    }

    private func upgrades(_ from: [String], to: [String], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let parsed = try PenParser.parse(data(from.joined(separator: ",")))
        let expected = try to.map { try json(Data($0.utf8)) }
        #expect(try written(parsed) == expected, sourceLocation: sourceLocation)
        #expect(try written(EditableDocument(from: parsed)) == expected, sourceLocation: sourceLocation)
        // What was written reads back, and is written the same again.
        let again = try PenParser.parse(PenParser.encodeForFile(parsed))
        #expect(try written(again) == expected, sourceLocation: sourceLocation)
    }

    @Test("A node's metadata dash is written natively, a retired offset staying in metadata untouched", arguments: [
        "frame", "rectangle", "ellipse", "polygon", "path", "line",
    ])
    func node(type: String) throws {
        try upgrades(
            [#"{"type":"\#(type)","id":"Nod01",\#(Self.meta(#""strokeDash":[8,4],"strokeDashOffset":2"#))}"#],
            to: [#"{"type":"\#(type)","id":"Nod01","strokeDash":[8,4],\#(Self.meta(#""strokeDashOffset":2"#))}"#]
        )
    }

    @Test("A ref's metadata dash and its entries' are written natively")
    func instance() throws {
        let ref = #"""
        {"type":"ref","id":"Ref01","ref":"Cmp01",\#(Self.meta(#""strokeDash":[6,3],"locked":true"#)),
         "descendants":{"Rec01":{\#(Self.meta(#""strokeDash":[2,2]"#))},"Slt01":{\#(Self.meta(#""strokeDash":null"#))}}}
        """#
        let upgraded = #"""
        {"type":"ref","id":"Ref01","ref":"Cmp01","strokeDash":[6,3],\#(Self.meta(#""locked":true"#)),
         "descendants":{"Rec01":{"strokeDash":[2,2]},"Slt01":{"strokeDash":[]}}}
        """#
        try upgrades([Self.component, ref], to: [Self.component, upgraded])
    }

    @Test("The dashes of nodes an instance writes itself are written natively")
    func writtenContent() throws {
        func rectangle(_ id: String, _ dash: String) -> String {
            #"{"type":"rectangle","id":"\#(id)",\#(dash)}"#
        }
        let kept = Self.meta(#""strokeDash":[5,5]"#)
        let native = #""strokeDash":[5,5]"#
        func nodes(_ dash: String, _ refDash: String) -> [String] {
            [
                Self.component,
                #"{"type":"ref","id":"Ref01","ref":"Cmp01","descendants":{"Slt01":{"children":[\#(rectangle("Fil01", dash))]}}}"#,
                #"{"type":"ref","id":"Ref02","ref":"Cmp01","descendants":{"Rec01":\#(rectangle("Rep01", dash))}}"#,
                #"{"type":"ref","id":"Ref03","ref":"Cmp01","children":[{"type":"frame","id":"Box01","children":[\#(rectangle("Deep1", dash))]},{"type":"ref","id":"Nst01","ref":"Cmp01",\#(refDash)}]}"#,
            ]
        }
        try upgrades(nodes(kept, kept), to: nodes(native, native))
    }

    @Test("A metadata dash the native key cannot spell stays in metadata")
    func unspellable() throws {
        let rectangle = #"{"type":"rectangle","id":"Rct01",\#(Self.meta(#""strokeDash":"wavy""#))}"#
        let text = #"{"type":"text","id":"Txt01","content":"a",\#(Self.meta(#""strokeDash":[8,4]"#))}"#
        let spelled = #"{"type":"rectangle","id":"Rct02",\#(Self.meta(#""strokeDash":[8,4]"#))}"#
        try upgrades([rectangle, text, spelled], to: [rectangle, text, #"{"type":"rectangle","id":"Rct02","strokeDash":[8,4]}"#])
    }

    @Test("A metadata dash a native one hides is kept as shadowedStrokeDash, and an equal one is not")
    func shadowed() throws {
        func rectangle(_ id: String, _ rest: String) -> String {
            #"{"type":"rectangle","id":"\#(id)","strokeDash":[8,4],\#(rest)}"#
        }
        let ref = #"{"type":"ref","id":"Ref01","ref":"Cmp01","strokeDash":[6,3],\#(Self.meta(#""strokeDash":[1,1]"#)),"descendants":{"Rec01":{"strokeDash":[2,2],\#(Self.meta(#""strokeDash":[9,9]"#))}}}"#
        let upgradedRef = #"{"type":"ref","id":"Ref01","ref":"Cmp01","strokeDash":[6,3],\#(Self.meta(#""shadowedStrokeDash":[1,1]"#)),"descendants":{"Rec01":{"strokeDash":[2,2],\#(Self.meta(#""shadowedStrokeDash":[9,9]"#))}}}"#
        try upgrades(
            [Self.component, rectangle("Dif01", Self.meta(#""strokeDash":[1,1]"#)), rectangle("Sam01", Self.meta(#""strokeDash":[8,4]"#)), ref],
            to: [Self.component, rectangle("Dif01", Self.meta(#""shadowedStrokeDash":[1,1]"#)), #"{"type":"rectangle","id":"Sam01","strokeDash":[8,4]}"#, upgradedRef]
        )
    }

    @Test("A write to another node upgrades the file's dashes and leaves everything else as it was")
    func writeElsewhere() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeDashUpgradeTests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = ActivityLog(home: directory.appendingPathComponent("home"))
        let url = directory.appendingPathComponent("design.pen")
        let other = #"{"type":"rectangle","id":"Oth01","name":"Other","width":10,"zzz":{"kept":[1]}}"#
        let dashed = #"{"type":"rectangle","id":"Rct01","name":"R",\#(Self.meta(#""strokeDash":[8,4]"#))}"#
        try PenParser.encodeCanonical(json(data(other, dashed))).write(to: url)
        try await PenFileTransaction.run(at: url, identity: "ana", log: log) { _, recorder in
            try recorder.apply(.setProperties(.init(nodeID: "Oth01", properties: ["common.name": .string("Renamed")])))
        }
        let expected = try PenParser.encodeCanonical(json(data(
            other.replacingOccurrences(of: "Other", with: "Renamed"),
            #"{"type":"rectangle","id":"Rct01","name":"R","strokeDash":[8,4]}"#
        )))
        #expect(try String(decoding: Data(contentsOf: url), as: UTF8.self) == String(decoding: expected, as: UTF8.self))
    }

    private static let plainRect = #"{"type":"rectangle","id":"Rct01","name":"R","width":10,"height":10,"strokeWidth":1,"strokeDash":[8,4]}"#

    private static let removal = EditOperation.setProperties(.init(nodeID: "Rct01", properties: ["kind.strokeDash": .null]))

    private static let addition = EditOperation.setProperties(.init(
        nodeID: "Rct01", properties: ["kind.strokeDash": .array([.int(1), .int(1)])]
    ))

    private static let added = #"{"type":"rectangle","id":"Rct01","name":"R","width":10,"height":10,"strokeWidth":1,"strokeDash":[1,1]}"#

    @Test("A dash removed and written again is native, through a save and an undo")
    func removeAndAdd() throws {
        let document = try editable(Self.plainRect)
        let removalUndo = try document.prepareInverse(of: Self.removal)
        try document.apply(Self.removal)
        let saved = try EditableDocument(from: PenParser.parse(PenParser.encodeForFile(document.materialize())))
        let additionUndo = try saved.prepareInverse(of: Self.addition)
        try saved.apply(Self.addition)
        #expect(try written(saved) == nodes(Self.added))
        for step in additionUndo + removalUndo {
            try saved.apply(step)
        }
        #expect(try written(saved) == nodes(Self.plainRect))
    }

    @Test("A replica joining after a removal writes the next dash natively, as the donor does")
    func joinedReplica() throws {
        let donor = try editable(Self.plainRect, peer: "a")
        _ = try donor.applyLocal(Self.removal)
        let transfer = try #require(donor.stateTransfer())
        let joiner = try EditableDocument(
            joining: JSONDecoder().decode(CRDTStateTransfer.self, from: JSONEncoder().encode(transfer)),
            peerID: PeerID(rawValue: "b")
        )
        try joiner.applyRemote(donor.applyLocal(Self.addition))
        #expect(try written(donor) == nodes(Self.added))
        #expect(try written(joiner) == nodes(Self.added))
    }

    @Test("An instance override of a dash is written natively, and the document is the one its file reads as")
    func overrideDash() throws {
        let ref = #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01"}"#
        let document = try editable(Self.component, ref)
        for (address, value) in [("Inst", AnyCodable.array([.int(1), .int(4)])), ("Inst/Box", .null)] {
            let plan = try BatchApplier.plan(
                .override(BatchOperation.OverrideOp(
                    target: #require(NodeAddress(address)), props: ["kind.strokeDash": value]
                )),
                in: document, tags: [:]
            )
            for operation in plan.operations {
                try document.apply(operation)
            }
        }
        // A null on a descendant draws it solid.
        let expected = #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","strokeDash":[1,4],"descendants":{"Rec01":{"strokeDash":[]}}}"#
        #expect(try written(document) == nodes(Self.component, expected))
        let reread = try EditableDocument(from: PenParser.parse(PenParser.encodeForFile(document.materialize())))
        #expect(reread.node(id: "Ref01") == document.node(id: "Ref01"))
    }

    @Test("A null override of an instance's root removes the instance's own value", arguments: [
        "kind.strokeDash", "kind.strokeMiterLimit",
    ])
    func rootNullRemoves(path: String) throws {
        let ref = #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01"}"#
        let document = try editable(Self.component, ref)
        let value: AnyCodable = path == "kind.strokeDash" ? .array([.int(1)]) : .int(2)
        for written in [value, .null] {
            let plan = try BatchApplier.plan(
                .override(BatchOperation.OverrideOp(target: #require(NodeAddress("Inst")), props: [path: written])),
                in: document, tags: [:]
            )
            for operation in plan.operations {
                try document.apply(operation)
            }
        }
        #expect(try written(document) == nodes(Self.component, ref))
    }

    @Test("An outer override of another metadata key keeps the dash an inner instance writes")
    func outerMetadataKeepsInnerDash() throws {
        let wrapper = #"""
        {"type":"frame","id":"Wrp01","name":"Wrap","reusable":true,"children":[
          {"type":"ref","id":"Nst01","name":"Nested","ref":"Cmp01","descendants":{"Rec01":{"strokeDash":[2,2]}}}]}
        """#
        let nested = #"""
        {"type":"ref","id":"Ref02","name":"Deep","ref":"Wrp01",
         "descendants":{"Nst01/Rec01":{"metadata":{"type":"woodcase","woodcase":{"strokeMiterLimit":2}}}}}
        """#
        let document = try editable(Self.component, wrapper, nested)
        let inner = try #require(
            document.expandRef(nodeID: "Ref02").expandedNode.kind.inlineChildren.first?.kind.inlineChildren.first
        )
        #expect(inner.strokeDash?.lengths == [2, 2])
        #expect(inner.strokeMiterLimit == 2)
    }

    @Test("A save through Pen loses no instance dash, so lint names none")
    func lintNamesNoDash() throws {
        let ref = #"""
        {"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01",\#(Self.meta(#""strokeDash":[6,3]"#)),
         "descendants":{"Rec01":{\#(Self.meta(#""strokeDash":[2,2]"#))}}}
        """#
        let document = try editable(Self.component, ref)
        let findings = try DocumentLinter.findings(in: document).filter { $0.check == .penDropsOverride }
        #expect(findings.isEmpty, "\(findings)")
    }
}
