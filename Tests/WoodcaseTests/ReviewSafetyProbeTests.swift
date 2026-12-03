//
//  ReviewSafetyProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for data safety across pages: regressions for what the review fixed,
/// and disabled probes for what it filed.
@MainActor
struct ReviewSafetyProbeTests {
    private static func parse(_ json: String) throws -> PenDocument {
        try PenParser.parse(Data(json.utf8))
    }

    private static func page(_ id: String, _ name: String, _ children: String) -> String {
        #"{"type":"page","id":"\#(id)","name":"\#(name)","children":[\#(children)]}"#
    }

    private static func file(_ pages: String...) throws -> PenDocument {
        try parse(#"{"version":"2.26","children":[\#(pages.joined(separator: ","))]}"#)
    }

    private static let box = #"{"id":"rect1","type":"rectangle","name":"Box","width":50,"height":50}"#
    private static let frame = #"{"id":"frm01","type":"frame","name":"F","width":50,"height":50,"children":[{"id":"kid01","type":"rectangle","width":5,"height":5}]}"#
    private static let comp = #"{"id":"comp1","type":"frame","name":"Chip","reusable":true,"width":20,"height":20,"children":[{"id":"lbl01","type":"rectangle","width":5,"height":5}]}"#
    private static let inst = #"{"id":"inst1","type":"ref","ref":"comp1","x":100}"#

    private static func session(_ document: PenDocument) -> DocumentSession {
        DocumentSession(document: document, author: Author(name: "ben", peerID: PeerID(rawValue: "p")), merger: .threeWay)
    }

    @Test("replace cannot give a node the page's id")
    func replaceRefusesPageID() throws {
        let document = try EditableDocument(from: Self.file(Self.page("pgOne", "Home", Self.frame)))
        let replacement = try Self.file(Self.page("x", "x", #"{"id":"frm01","type":"frame","children":[{"id":"pgOne","type":"rectangle"}]}"#))
        #expect(throws: EditingError.duplicateNodeID(id: "pgOne")) {
            try document.apply(.replaceSubtree(EditOperation.ReplaceSubtree(node: replacement.firstPageChildren[0])))
        }
    }

    @Test(
        "a node inside a variants set keeps its id to itself",
        .disabled("Issue iFYUs9: ids inside a variants set are not reserved")
    )
    func variantChildIDsAreTaken() throws {
        let set = #"{"type":"variants","id":"set01","reusable":{"size":["small"]},"children":[{"type":"frame","id":"vSmal","reusable":{"size":"small"}}]}"#
        let document = try EditableDocument(from: Self.file(Self.page("pgOne", "Home", set)))
        let node = try Self.file(Self.page("x", "x", #"{"id":"vSmal","type":"rectangle"}"#)).firstPageChildren[0]
        #expect(throws: EditingError.duplicateNodeID(id: "vSmal")) {
            try document.apply(.insertNode(EditOperation.InsertNode(node: node, parentID: nil, index: 0, pageID: nil)))
        }
    }

    @Test("retargeting a ref to a variants set while writing overrides is refused")
    func retargetWithOverrides() throws {
        let set = #"{"type":"variants","id":"set01","reusable":{"size":["small"]},"children":[]}"#
        let document = try EditableDocument(from: Self.file(Self.page("pgOne", "Home", [Self.comp, set, Self.inst].joined(separator: ","))))
        var kind = try #require(document.nodes["inst1"]).kind
        guard case var .ref(data) = kind else { return }
        data.ref = "set01"
        data.rootOverrides = ["opacity": .double(0.5)]
        kind = .ref(data)
        #expect(throws: (any Error).self) {
            try document.apply(.updateKind(EditOperation.UpdateKind(nodeID: "inst1", kind: kind)))
        }
    }

    @Test("a ref to a library's variants set takes no override")
    func importedVariantSetTakesNoOverride() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("revsafe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let set = #"{"type":"variants","id":"set01","reusable":{"size":["small"]},"children":[]}"#
        try Data(#"{"version":"2.26","children":[\#(Self.page("page", "Page 1", set))]}"#.utf8)
            .write(to: directory.appendingPathComponent("lib.pen"))
        let url = directory.appendingPathComponent("use.pen")
        let ref = #"{"type":"ref","id":"inst1","ref":"L:set01"}"#
        let bytes = Data(#"{"version":"2.26","imports":{"L":"lib.pen"},"children":[\#(Self.page("page", "Page 1", ref))]}"#.utf8)
        try bytes.write(to: url)
        await #expect(throws: EditingError.variantSetUnsupported(refID: "inst1", setID: "L:set01")) {
            _ = try await PenFileTransaction.run(at: url) { document in
                try document.apply(.overrideRoot(EditOperation.OverrideRoot(refNodeID: "inst1", properties: ["fill": .string("#ff0000")])))
            }
        }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test("copying an instance of a component on page two carries its definition")
    func clipCarriesComponentFromLaterPage() throws {
        let source = try EditableDocument(from: Self.file(Self.page("pgOne", "Home", Self.inst), Self.page("pgTwo", "Parts", Self.comp)))
        let clip = try PenClip.extract(nodeIDs: ["inst1"], from: source)
        let ids = clip.document.firstPageChildren.map(\.id)
        #expect(ids.contains("comp1"), "clip roots: \(ids)")
    }

    @Test("a session follows a file that moved boards between pages", arguments: [0, 1, 2, 3])
    func sessionRepaginates(scenario: Int) throws {
        let one = try Self.file(Self.page("pgOne", "Home", [Self.box, Self.frame, Self.comp, Self.inst].joined(separator: ",")))
        let moved = try Self.file(
            Self.page("pgOne", "Home", [Self.box, Self.inst].joined(separator: ",")),
            Self.page("pgTwo", "Parts", [Self.comp, Self.frame].joined(separator: ","))
        )
        let nested = try Self.file(
            Self.page("pgOne", "Home", #"{"id":"wrap1","type":"frame","children":[\#(Self.box),\#(Self.inst)]}"#),
            Self.page("pgTwo", "Parts", [Self.comp, Self.frame].joined(separator: ","))
        )
        let reordered = try Self.file(
            Self.page("pgTwo", "Parts", [Self.comp, Self.frame].joined(separator: ",")),
            Self.page("pgOne", "Home", [Self.box, Self.inst].joined(separator: ","))
        )
        let pair: (PenDocument, PenDocument) = switch scenario {
        case 0: (one, moved)
        case 1: (moved, one)
        case 2: (one, nested)
        default: (moved, reordered)
        }
        let session = Self.session(pair.0)
        let change = try session.commitFile(pair.1, author: nil)
        let merged = session.document.materialize()
        let ids = merged.pages.map { page in "\(page.id): \(page.children.map(\.id))" }
        #expect(merged == pair.1, "conflicts \(change.conflicts), ops \(change.applied.count), pages \(ids)")
        #expect(!session.hasUnsyncedChanges)
        #expect(!change.applied.isEmpty)
    }

    @Test("a replica can join after the file moved a board to a later page")
    func joinAfterMove() throws {
        let before = try Self.file(Self.page("pgOne", "Home", [Self.box, Self.frame].joined(separator: ",")))
        let after = try Self.file(Self.page("pgOne", "Home", Self.box), Self.page("pgTwo", "Parts", Self.frame))
        let session = DocumentSession(
            document: before, author: Author(name: "ben", peerID: PeerID(rawValue: "a")),
            collaborative: true, merger: .threeWay
        )
        let change = try session.commitFile(after, author: nil)
        #expect(change.conflicts.map(\.kind) == [.pagesNotMerged])
        let transfer = try #require(session.document.stateTransfer())
        let joined = try EditableDocument(joining: transfer, peerID: PeerID(rawValue: "b"))
        #expect(joined.materialize() == before)
    }

    @Test("a change confined to later pages or the page name is not an empty change nobody hears of")
    func pageOnlyChangeIsAnnounced() throws {
        let before = try Self.file(Self.page("pgOne", "Home", Self.box))
        let after = try Self.file(Self.page("pgOne", "Home", Self.box), Self.page("pgTwo", "Parts", Self.frame))
        let session = Self.session(before)
        let change = try session.commitFile(after, author: nil)
        #expect(session.document.materialize() == after)
        #expect(change.sequence > 0, "sequence \(change.sequence), session \(session.sequence)")
        #expect(!change.applied.isEmpty)
        #expect(change.invalidation.documentLevel.contains(.pageList))
    }

    @Test("a direct merge takes a page rename", arguments: [false, true])
    func directMergeRenamedPage(laterPage: Bool) throws {
        let first = Self.page("pgOne", "Home", Self.box)
        let base = try EditableDocument(from: Self.file(first, Self.page("pgTwo", "Parts", Self.frame)))
        let theirs = try EditableDocument(from: laterPage
            ? Self.file(first, Self.page("pgTwo", "Renamed", Self.frame))
            : Self.file(Self.page("pgOne", "Renamed", Self.box), Self.page("pgTwo", "Parts", Self.frame)))
        let ours = EditableDocument(from: base.materialize())

        let result = DocumentMerge.merge(base: base, ours: ours, theirs: theirs)
        for operation in result.operations {
            try ours.apply(operation)
        }

        #expect(ours.materialize() == theirs.materialize())
        #expect(!result.keepsLocalChanges)
    }

    @Test("a session merges a one-page file Pen renamed, keeping pending edits")
    func sessionRenamedPage() throws {
        let before = try Self.file(Self.page("pgOne", "Home", Self.box))
        let after = try Self.file(Self.page("pgNew", "Renamed", Self.box))
        let session = Self.session(before)
        var common = try #require(session.document.nodes["rect1"]).common
        common.name = "Mine"
        try session.submit(.local(LocalEdit(operations: [.updateCommon(EditOperation.UpdateCommon(nodeID: "rect1", common: common))])))
        _ = try session.commitFile(after, author: nil)
        let merged = session.document.materialize()
        #expect(merged.pages.map(\.id) == ["pgNew"])
        #expect(merged.pages.map(\.name) == ["Renamed"])
        #expect(merged.firstPageChildren.first?.common.name == "Mine")
    }

    @Test("a diff between documents with different page ids applies")
    func diffDifferentPageIDs() throws {
        let from = try EditableDocument(from: Self.file(Self.page("page", "Page 1", Self.box)))
        let to = try EditableDocument(from: Self.file(Self.page("pgOther", "Page 1", [Self.box, #"{"id":"page","type":"rectangle"}"#].joined(separator: ","))))
        for operation in DocumentMerge.diff(from: from, to: to) {
            try from.apply(operation)
        }
        #expect(from.materialize() == to.materialize())
    }

    @Test("undo of a delete is refused once the file's later page holds the id")
    func undoAfterGainingPage() throws {
        let before = try Self.file(Self.page("pgOne", "Home", [Self.box, Self.frame].joined(separator: ",")))
        let session = Self.session(before)
        try session.submit(.local(LocalEdit(operations: [.deleteNode(EditOperation.DeleteNode(nodeID: "frm01"))])))
        let after = try Self.file(Self.page("pgOne", "Home", [Self.box, Self.frame].joined(separator: ",")), Self.page("pgTwo", "Parts", Self.comp))
        _ = try session.commitFile(after, author: nil)
        _ = try? session.submit(.undo)
        let merged = session.document.materialize()
        #expect(merged.pages.count == 2)
        #expect(merged.firstPageChildren.map(\.id).filter { $0 == "frm01" }.count == 1)
    }

    @Test("a local edit pending when the file moved its board to a later page leaves one copy")
    func pendingEditOnMovedBoard() throws {
        let before = try Self.file(Self.page("pgOne", "Home", [Self.box, Self.frame].joined(separator: ",")))
        let session = Self.session(before)
        var common = try #require(session.document.nodes["frm01"]).common
        common.name = "Mine"
        try session.submit(.local(LocalEdit(operations: [.updateCommon(EditOperation.UpdateCommon(nodeID: "frm01", common: common))])))
        let after = try Self.file(Self.page("pgOne", "Home", Self.box), Self.page("pgTwo", "Parts", Self.frame))
        let change = try session.commitFile(after, author: nil)
        let merged = session.document.materialize()
        let copies = merged.allPageChildren.filter { $0.id == "frm01" }.count
        #expect(copies == 1, "copies \(copies), conflicts \(change.conflicts)")
    }
}
