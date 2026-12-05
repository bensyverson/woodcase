//
//  RepointDetachFixture.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Documents whose instances repoint a nested `ref` by writing `ref` over it, and what
/// every instance draws before and after an edit.
@MainActor
enum RepointDetachFixture {
    /// The components every case places.
    private static let components = """
    {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
      {"id": "Lbl", "type": "text", "content": "Default", "fill": "#000000"}]},
    {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
      {"id": "Txt", "type": "text", "content": "Other", "fill": "#000000"}]},
    {"id": "Box", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
      {"id": "Hol", "type": "frame", "slot": [], "width": 80, "height": 30}]},
    {"id": "Crd", "type": "frame", "reusable": true, "width": 100, "height": 60, "children": [
      {"id": "Nst", "type": "ref", "ref": "Btn"}]}
    """

    /// `Alt` shown only through repoints: on a page instance, on one inside a
    /// component, on one a slot fill writes, and through a nested instance's path.
    static let onlyRepointed = """
    {"version": "2.26", "children": [
      \(components),
      {"id": "Uswp", "type": "ref", "ref": "Crd",
       "descendants": {"Nst": {"ref": "Alt", "opacity": 0.5}, "Nst/Txt": {"content": "SWAPPED"}}},
      {"id": "Hld", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Sw2", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
      {"id": "Uhld", "type": "ref", "ref": "Hld"},
      {"id": "Ufil", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Wrp", "type": "ref", "ref": "Crd",
         "descendants": {"Nst": {"ref": "Alt"}, "Nst/Txt": {"content": "FILLED"}}}]}}},
      {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"opacity": 0.25}}}]},
      {"id": "Udp", "type": "ref", "ref": "Mid",
       "descendants": {"Pla/Nst": {"ref": "Alt"}}}
    ]}
    """

    /// Repoints of `ref`s that a detach or a delete turns into plain nodes: one under
    /// an intermediate override, one with a path into what it shows, one a slot fill
    /// writes inside a component, and one a stranded instance expands in turn.
    static let repointsOfDetached = """
    {"version": "2.26", "children": [
      \(components),
      {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"opacity": 0.25}}}]},
      {"id": "Umid", "type": "ref", "ref": "Mid",
       "descendants": {"Pla/Nst": {"ref": "Alt"}}},
      {"id": "Uown", "type": "ref", "ref": "Crd",
       "descendants": {"Nst": {"ref": "Alt"}, "Nst/Txt": {"content": "OWN"}}},
      {"id": "Bt2", "type": "frame", "reusable": true, "width": 40, "height": 20, "children": [
        {"id": "Lb2", "type": "text", "content": "two"}]},
      {"id": "Pee", "type": "frame", "reusable": true, "children": [
        {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Fff", "type": "ref", "ref": "Bt2"}]}}}]},
      {"id": "Ufff", "type": "ref", "ref": "Pee",
       "descendants": {"Fff": {"ref": "Alt"}, "Fff/Txt": {"content": "FILLREF"}}},
      {"id": "Grp", "type": "frame", "children": [
        {"id": "Cr3", "type": "frame", "reusable": true, "width": 100, "height": 60, "children": [
          {"id": "Ns3", "type": "ref", "ref": "Bt3"}]},
        {"id": "Bt3", "type": "frame", "reusable": true, "width": 40, "height": 20, "children": [
          {"id": "Lb3", "type": "text", "content": "three"}]}]},
      {"id": "Md3", "type": "frame", "reusable": true, "children": [
        {"id": "Pl3", "type": "ref", "ref": "Cr3"}]},
      {"id": "Uexp", "type": "ref", "ref": "Md3",
       "descendants": {"Pl3/Ns3": {"ref": "Alt"}}}
    ]}
    """

    static func editable(_ json: String, collaborative: Bool = false) throws -> EditableDocument {
        let document = try PenParser.parse(Data(json.utf8))
        if collaborative {
            return EditableDocument(from: document, peerID: PeerID(rawValue: "peer-ana"))
        }
        return EditableDocument(from: document)
    }

    static func encoded(_ document: EditableDocument) throws -> String {
        try String(decoding: PenParser.encodeCanonical(document.materialize()), as: UTF8.self)
    }

    /// What each page instance whose id starts with `U` draws, ids left out, since a
    /// copy takes new ones.
    static func drawings(
        _ document: EditableDocument, rootsNamed isDrawn: (String) -> Bool = { $0.hasPrefix("U") }
    ) throws -> [String: String] {
        let expanded = PenRefExpander.expand(document.materialize())
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var result: [String: String] = [:]
        for node in expanded.pages[0].children where isDrawn(node.id) {
            let text = try String(decoding: encoder.encode(node), as: UTF8.self)
            result[String(node.id.prefix { $0 != "/" })] = text.replacing(/"id":"[^"]*",?/, with: "")
        }
        return result
    }

    /// Every id the file writes more than once, which Pen refuses to load as written.
    static func duplicateIDs(_ document: EditableDocument) throws -> [String] {
        let text = try encoded(document)
        let ids = text.matches(of: /"id" ?: ?"([^"]*)"/).map { String($0.output.1) }
        return Dictionary(grouping: ids, by: \.self).filter { $0.value.count > 1 }.keys.sorted()
    }

    /// Expects every instance to draw what it drew, a component moved to a new place
    /// handing its instances that place aside, and no key to be left naming nothing.
    static func expectSameDrawings(
        _ document: EditableDocument, as drawn: [String: String], movedComponent: Bool = false
    ) throws {
        let now = try drawings(document)
        // An instance of a component the edit deleted is detached into a copy under a new
        // id: its drawing must be among those the other roots draw.
        let copies = try drawings(document, rootsNamed: { _ in true })
        #expect(!drawn.isEmpty)
        for (id, was) in drawn {
            let unplaced = now[id]?.replacing(/,"[xy]":[0-9]+/, with: "")
            let drawnNow = movedComponent ? unplaced : now[id]
            #expect(drawnNow == was || (now[id] == nil && copies.values.contains(was)), "\(id)")
        }
        let doubled = try duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
        let orphans = try DocumentLinter.findings(in: document).filter { $0.check == .overrideTargetNotFound }
        #expect(orphans.isEmpty, "\(orphans)")
    }
}
