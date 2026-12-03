//
//  RandomEditGenerator+Pages.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// The page set: the page operations, boards moved and created on any page, and the
/// merge set retargeted across the pages.
extension RandomEditGenerator {
    /// Draws one operation from the page set, or `nil` when the draw finds nothing to
    /// act on.
    ///
    /// - Parameters:
    ///   - doc: The document the operation is meant for.
    ///   - label: A short label, folded into the ids and names the operation mints.
    ///   - index: The operation's position in the run, folded in the same way.
    mutating func pageOperation(for doc: EditableDocument, label: String, index: Int) -> EditOperation? {
        let nodeIDs = Array(doc.allNodeIDs).sorted()
        switch Int.random(in: 0 ..< 16, using: &rng) {
        case 0: return insertPage(in: doc, id: "\(label)_p\(index)")
        case 1, 2:
            return .deletePage(EditOperation.DeletePage(
                pageID: randomPage(in: doc), instances: Bool.random(using: &rng) ? .detach : .refuse
            ))
        case 3:
            return .movePage(EditOperation.MovePage(
                pageID: randomPage(in: doc), index: Int.random(in: 0 ..< doc.pages.count, using: &rng)
            ))
        case 4: return updatePage(in: doc, label: "\(label)\(index)")
        case 5, 6:
            guard let nodeID = nodeIDs.randomElement(using: &rng) else { return nil }
            let page = randomPage(in: doc)
            return .moveNode(EditOperation.MoveNode(nodeID: nodeID, index: boardIndex(on: page, in: doc), pageID: page))
        case 7:
            let id = "\(label)_b\(index)"
            let page = randomPage(in: doc)
            return .insertNode(EditOperation.InsertNode(
                node: PenNode(id: id, common: PenNodeCommon(name: id), kind: leafKind()),
                index: boardIndex(on: page, in: doc), pageID: page
            ))
        default:
            return mergeOperation(for: doc, label: label, index: index).map { retargeted($0, in: doc) }
        }
    }

    /// A random page of the document.
    private mutating func randomPage(in doc: EditableDocument) -> String {
        doc.pages.map(\.id).randomElement(using: &rng) ?? doc.firstPageID
    }

    /// Sometimes a position among a page's boards, else `nil`.
    private mutating func boardIndex(on page: String, in doc: EditableDocument) -> Int? {
        guard Bool.random(using: &rng) else { return nil }
        return Int.random(in: 0 ... doc.rootIDs(onPage: page).count, using: &rng)
    }

    /// A new page holding up to two boards: a leaf, a declared-empty frame, a component
    /// or an instance of one.
    private mutating func insertPage(in doc: EditableDocument, id: String) -> EditOperation {
        let components = doc.componentRegistry.keys.sorted()
        let children: [PenNode] = (0 ..< Int.random(in: 0 ... 2, using: &rng)).map { slot in
            let nodeID = "\(id)n\(slot)"
            let kind: PenNode.Kind = switch Int.random(in: 0 ..< 4, using: &rng) {
            case 0: leafKind()
            case 1: .frame(PenNode.FrameData(children: []))
            case 2: components.randomElement(using: &rng).map { .ref(PenNode.RefData(ref: $0)) } ?? leafKind()
            default: .frame(PenNode.FrameData(width: .fixed(40)))
            }
            var common = PenNodeCommon(name: nodeID)
            if case .frame = kind, Bool.random(using: &rng) {
                common.reusable = true
            }
            return PenNode(id: nodeID, common: common, kind: kind)
        }
        let extras = Bool.random(using: &rng) ? PenExtras(["zz": .int(Int.random(in: 0 ..< 9, using: &rng))]) : PenExtras()
        return .insertPage(EditOperation.InsertPage(
            page: PenPage(id: id, name: id, children: children, extras: extras),
            index: Bool.random(using: &rng) ? Int.random(in: 0 ... doc.pages.count, using: &rng) : nil
        ))
    }

    /// A page renamed, unnamed, or given or stripped of an extra.
    private mutating func updatePage(in doc: EditableDocument, label: String) -> EditOperation? {
        guard let page = doc.page(id: randomPage(in: doc)) else { return nil }
        var name = page.name
        var extras = page.extras
        switch Int.random(in: 0 ..< 4, using: &rng) {
        case 0: name = label
        case 1: name = nil
        case 2: extras = PenExtras(["zz": .string(label)])
        default:
            name = label
            extras = PenExtras()
        }
        return .updatePage(EditOperation.UpdatePage(pageID: page.id, name: name, extras: extras))
    }

    /// A top-level insert or move of the merge set, sent to a random page: the set
    /// itself only ever names the first, or none.
    private mutating func retargeted(_ operation: EditOperation, in doc: EditableDocument) -> EditOperation {
        switch operation {
        case var .insertNode(insert) where insert.parentID == nil:
            insert.pageID = randomPage(in: doc)
            insert.index = nil
            return .insertNode(insert)
        case var .moveNode(move) where move.newParentID == nil && Bool.random(using: &rng):
            move.pageID = randomPage(in: doc)
            move.index = nil
            return .moveNode(move)
        default:
            return operation
        }
    }
}
