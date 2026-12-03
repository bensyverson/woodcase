//
//  CRDTDocument+Replacement.swift
//  Woodcase
//

import Foundation

/// A type change, replicated as the replacement of one node under its own id.
///
/// The CRDT has no register for a node's type: its property registers are paths into one
/// kind's vocabulary, and a path the new kind lacks names nothing. So a local
/// ``EditOperation/UpdateKind`` that changes the kind's case is sent as the old node's
/// delete and the new node's create, at the place it held — operations every peer already
/// converges on (Ben's ruling, 2026-10-29, issue z3B2wU). The create that brings the id
/// back is its new generation: the existence register's timestamp, which a late write to
/// the old node is judged against exactly as one racing a delete and its undo is
/// (<doc:CRDTArchitecture>, Replacing a node under its own id).
extension CRDTDocument {
    /// Whether an ``EditOperation/UpdateKind`` changes the node's type, and so
    /// replicates as a replacement rather than as per-path writes.
    ///
    /// - Parameters:
    ///   - op: The kind write.
    ///   - node: The node as the flat store holds it.
    /// - Returns: `true` when the kind's case differs.
    static func isRetype(_ op: EditOperation.UpdateKind, of node: PenNode) -> Bool {
        node.kind.typeName != op.kind.typeName
    }

    /// Emits the replacement of one node by a node of another type, under the same id
    /// and at the same place.
    ///
    /// The delete names the node alone: its children keep their tree moves and list
    /// entries, so a container retyped to another container keeps them. The create
    /// carries the node's common data and extras with the new kind, declaring an empty
    /// child list exactly when the flat store will (``EditableDocument`` applies the same
    /// `updateKind`), and goes back after the node's predecessor in its parent's list.
    ///
    /// - Parameters:
    ///   - op: The kind write, which ``isRetype(_:of:)`` accepted.
    ///   - node: The node as the flat store holds it.
    ///   - document: The flat store, for the node's parent and declaration.
    /// - Returns: The operations to broadcast, in application order.
    func processLocalReplacement(
        _ op: EditOperation.UpdateKind,
        of node: PenNode,
        document: EditableDocument
    ) -> [CRDTOperation] {
        let parentID = document.parents[node.id]
        let listID = parentID ?? Self.rootListID
        let index = childrenLists[listID]?.elements.firstIndex(of: node.id)
        var ops: [CRDTOperation] = []

        let deleteOp = makeOp(.deleteNode(CRDTOperation.DeleteNode(nodeID: node.id)))
        ops.append(deleteOp)
        recordExistence(of: node.id, alive: false, at: deleteOp.id, holding: nil)
        for (entryListID, positionID) in findAllEntries(for: node.id) {
            childrenLists[entryListID]?.delete(positionID: positionID)
            ops.append(makeOp(.listDelete(CRDTOperation.ListDelete(listID: entryListID, positionID: positionID))))
        }

        let declares = op.kind.canHaveChildren
            && (op.emptyChildren.map { $0 == .declared } ?? (document.children[node.id] != nil))
        let replacement = PenNode(
            id: node.id, common: node.common, kind: op.kind.withChildren(declares ? [] : nil), extras: node.extras
        )
        let createOp = makeOp(.createNode(CRDTOperation.CreateNode(node: replacement.inStoredForm(), parentID: parentID)))
        ops.append(createOp)
        recordExistence(of: node.id, alive: true, at: createOp.id, holding: nil)
        recordCreateDeclarations(of: replacement, under: parentID, at: createOp.id)
        treeMove.applyMove(TreeMoveCRDT.MoveOp(timestamp: createOp.id, nodeID: node.id, newParentID: parentID))

        if childrenLists[listID] == nil {
            childrenLists[listID] = RGAList<String>()
        }
        let afterPos: PositionID? = if let index {
            index > 0 ? childrenLists[listID]?.positionID(atIndex: index - 1) : nil
        } else {
            childrenLists[listID].flatMap { $0.count > 0 ? $0.positionID(atIndex: $0.count - 1) : nil }
        }
        let insertTimestamp = nextPositionTimestamp()
        childrenLists[listID]?.insert(node.id, after: afterPos, timestamp: insertTimestamp)
        ops.append(makeOp(.listInsert(CRDTOperation.ListInsert(
            listID: listID, elementID: node.id, afterPositionID: afterPos, positionTimestamp: insertTimestamp
        ))))
        return ops
    }
}
