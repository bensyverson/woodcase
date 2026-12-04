//
//  EditableDocument+FormatGuards.swift
//  Woodcase
//

import Foundation

/// Guards for what format 2.26 holds that a write must not make: a `reusable` Pen drops.
extension EditableDocument {
    /// The node types Pen drops `reusable` from.
    private static let typesWithoutReusable: Set<PenNode.NodeType> = [.note, .browser]

    /// Refuses a write that would make a note or a browser reusable.
    ///
    /// - Parameters:
    ///   - node: The node as it would be written.
    ///   - current: The node it replaces; a `reusable` it already holds passes.
    /// - Throws: ``EditingError/reusableNotKept(nodeID:type:)``, for an authored write
    ///   (``WritePolicy/authored``).
    func refuseReusablePenDrops(_ node: PenNode, replacing current: PenNode?) throws {
        guard _writePolicy == .authored, let type = node.kind.nodeType, Self.typesWithoutReusable.contains(type),
              let reusable = node.common.reusable, reusable != false, reusable != current?.common.reusable
        else { return }
        throw EditingError.reusableNotKept(nodeID: node.id, type: type.rawValue)
    }

    /// Refuses a subtree about to be written that makes a note or a browser reusable.
    ///
    /// - Parameters:
    ///   - subtree: The subtree, at any depth.
    ///   - origin: Where the subtree's values come from; every node is judged either way, but a copy
    ///     carries a `reusable` the file already holds on a node of that type
    ///     (``EditOperation/InsertNode/Origin/carried``).
    /// - Throws: ``EditingError/reusableNotKept(nodeID:type:)``.
    func refuseReusablePenDrops(in subtree: PenNode, origin: EditOperation.InsertNode.Origin = .authored) throws {
        guard _writePolicy == .authored else { return }
        let holdings = CarriedHoldings(of: self)
        var pending = [subtree]
        while let node = pending.popLast() {
            if origin == .carried, let type = node.kind.nodeType, Self.typesWithoutReusable.contains(type),
               let reusable = node.common.reusable,
               holdings.reusables.contains(CarriedHoldings.Held(type: node.kind.nodeType, reusable: reusable))
            {
                pending += node.kind.inlineChildren.reversed()
                continue
            }
            try refuseReusablePenDrops(node, replacing: nodes[node.id])
            pending += node.kind.inlineChildren.reversed()
        }
    }
}
