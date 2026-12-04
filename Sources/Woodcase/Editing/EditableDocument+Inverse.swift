//
//  EditableDocument+Inverse.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// Captures pre-mutation state and returns the inverse operation(s).
    ///
    /// Call **before** applying the operation. The returned operations, when applied
    /// in order after the forward operation, will undo its effects.
    ///
    /// Most operations return a single-element array. An insert or a move into a container
    /// written without a `children` key is followed by the ``EditOperation/updateKind(_:)``
    /// that takes the list away again. An ``EditOperation/updateKind(_:)`` that moves a
    /// dash among a ref's overrides to the node's metadata is followed by the write that
    /// puts the metadata back. ``EditOperation/detachRef(_:)``
    /// returns two operations (delete expanded subtree + re-insert original ref), and a
    /// delete that detaches instances returns the re-insert followed by that pair for
    /// each instance. Both are complete before the operation runs: a detach's ids are
    /// derived (``SubtreeIDPlan/detaching(_:refID:replica:avoiding:)``), so the subtree it will
    /// insert is known in advance and needs no completion step afterwards.
    ///
    /// - Parameter operation: The operation about to be applied.
    /// - Returns: The inverse operation(s) that undo this operation.
    /// - Throws: ``EditingError`` if required nodes/data can't be found.
    func prepareInverse(of operation: EditOperation) throws -> [EditOperation] {
        switch operation {
        case let .moveNode(op):
            try prepareInverseMove(op)
        case let .insertNode(op):
            [prepareInverseInsert(op)] + undeclaring(op.parentID)
        case let .deleteNode(op):
            try prepareInverseDelete(op)
        case let .replaceSubtree(op):
            try [prepareInverseReplaceSubtree(op)]
        case let .updateCommon(op):
            try [prepareInverseUpdateCommon(op)]
        case let .updateKind(op):
            try prepareInverseUpdateKind(op)
        case let .setProperties(op):
            try [prepareInverseSetProperties(op)]
        case let .overrideDescendant(op):
            try [prepareInverseOverrideDescendant(op)]
        case let .overrideRoot(op):
            try [prepareInverseOverrideRoot(op)]
        case let .detachRef(op):
            try prepareInverseDetachRef(op)
        case let .addVariable(op):
            [prepareInverseAddVariable(op)]
        case let .updateVariable(op):
            try [prepareInverseUpdateVariable(op)]
        case let .removeVariable(op):
            try [prepareInverseRemoveVariable(op)]
        case let .addImport(op):
            [prepareInverseAddImport(op)]
        case let .updateImport(op):
            try [prepareInverseUpdateImport(op)]
        case let .removeImport(op):
            try [prepareInverseRemoveImport(op)]
        case let .addThemeAxis(op):
            [prepareInverseAddThemeAxis(op)]
        case let .updateThemeAxis(op):
            try [prepareInverseUpdateThemeAxis(op)]
        case let .removeThemeAxis(op):
            try [prepareInverseRemoveThemeAxis(op)]
        case let .setDocumentProperties(op):
            try [prepareInverseSetDocumentProperties(op)]
        case let .insertPage(op):
            [prepareInverseInsertPage(op)]
        case let .deletePage(op):
            try prepareInverseDeletePage(op)
        case let .movePage(op):
            try [prepareInverseMovePage(op)]
        case let .updatePage(op):
            try [prepareInverseUpdatePage(op)]
        }
    }
}

// MARK: - Structural Inverses

extension EditableDocument {
    /// The step that takes away the child list a node gains by receiving its first
    /// child, for the inverse of an insert or a move into a container written without a
    /// `children` key: once that child has left again, the list would stay as
    /// `"children": []`.
    ///
    /// - Parameter parentID: The node about to receive a child, or `nil` for a page.
    /// - Returns: The step, or none when the parent declares a list already.
    private func undeclaring(_ parentID: String?) -> [EditOperation] {
        guard let parentID, children[parentID] == nil, let parent = nodes[parentID] else { return [] }
        return [.updateKind(EditOperation.UpdateKind(nodeID: parentID, kind: parent.kind, emptyChildren: .absent))]
    }

    /// Inverse of move: move back to old parent at old index.
    private func prepareInverseMove(_ op: EditOperation.MoveNode) throws -> [EditOperation] {
        guard nodes[op.nodeID] != nil else {
            throw EditingError.nodeNotFound(id: op.nodeID)
        }
        let oldParentID = parents[op.nodeID]
        let root = rootPosition(of: op.nodeID)
        let oldIndex: Int? = if let oldParentID {
            children[oldParentID]?.firstIndex(of: op.nodeID)
        } else {
            root?.index
        }
        return [.moveNode(EditOperation.MoveNode(
            nodeID: op.nodeID,
            newParentID: oldParentID,
            index: oldIndex,
            pageID: root?.pageID
        ))] + undeclaring(op.newParentID)
    }

    /// Inverse of insert: delete the inserted node. Replayed as the redo of a delete,
    /// it follows an edit that left instances under dropped spellings as written, so it
    /// refuses only for those the document draws.
    private func prepareInverseInsert(_ op: EditOperation.InsertNode) -> EditOperation {
        .deleteNode(EditOperation.DeleteNode(nodeID: op.node.id, instances: .refuseDrawn))
    }

    /// Inverse of delete: re-insert the full subtree at its current position.
    ///
    /// A delete that detaches instances first is several steps forward — detach each
    /// instance, then delete — so its inverse is those steps undone in reverse: the
    /// deleted subtree back first, so the component exists before anything points at
    /// it again, then each detach undone, last first.
    ///
    /// - Returns: The insert that restores the deleted subtree, followed by a detach
    ///   inverse per instance the delete will detach, then the connector ends those
    ///   detaches and the fill detaches rewrite put back, then each slot fill the delete rewrites
    ///   (``fillDetaches(deleting:besides:)``) as it stood.
    private func prepareInverseDelete(_ op: EditOperation.DeleteNode) throws -> [EditOperation] {
        let subtree = try materializeSubtree(rootID: op.nodeID)
        let parentID = parents[op.nodeID]
        let root = rootPosition(of: op.nodeID)
        let index: Int? = if let parentID {
            children[parentID]?.firstIndex(of: op.nodeID)
        } else {
            root?.index
        }
        let restore: [EditOperation] = [.insertNode(EditOperation.InsertNode(
            node: subtree,
            parentID: parentID,
            index: index,
            pageID: root?.pageID
        ))]

        guard op.instances == .detach else { return restore }
        let plans = try detachPlans(deleting: op)
        return try restore + detachInverses(of: plans, fills: fillDetaches(deleting: op, besides: plans))
    }

    /// What takes back the detaches a detaching delete — of a node or a page — makes
    /// before it removes anything: each detach undone, last first, then the connector
    /// ends, then the slot fills it rewrote.
    func detachInverses(of plans: [PlannedDetach], fills: [PlannedFillDetach]) throws -> [EditOperation] {
        var inverse: [EditOperation] = []
        for plan in plans.reversed() {
            try inverse.append(contentsOf: structuralDetachInverse(of: plan, besides: plans))
        }
        // The fills were rewritten first, so they are put back last. The connectors go
        // back to their kind before the whole run, which no step of it depends on.
        // Those a key rewrite carries go back with its restore.
        let restored = try fills.reversed().filter { !$0.isRewrittenWhole }.map { fill in
            try prepareInverseOverrideDescendant(fill.override)
        }
        return inverse + connectorRestores(for: plans, fills: fills) + restored
    }

    /// Inverse of a replace: replace it right back with the subtree it had.
    ///
    /// A replace is its own inverse's shape, which is what makes "rebuild it" undoable
    /// in one step: the node never left its place, so the undo has no position to
    /// reconstruct and restores the subtree exactly as the document held it.
    private func prepareInverseReplaceSubtree(_ op: EditOperation.ReplaceSubtree) throws -> EditOperation {
        try .replaceSubtree(EditOperation.ReplaceSubtree(node: materializeSubtree(rootID: op.node.id)))
    }
}

// MARK: - Property Inverses

extension EditableDocument {
    /// Inverse of updateCommon: restore old common properties.
    private func prepareInverseUpdateCommon(_ op: EditOperation.UpdateCommon) throws -> EditOperation {
        guard let node = nodes[op.nodeID] else {
            throw EditingError.nodeNotFound(id: op.nodeID)
        }
        return .updateCommon(EditOperation.UpdateCommon(
            nodeID: op.nodeID,
            common: node.common
        ))
    }

    /// Inverse of updateKind: restore old kind data, and for a container holding no
    /// children, whether it declared its empty list. A write that moves a dash among a
    /// ref's overrides to the node's metadata, as a retype can, is followed by the
    /// write that puts the metadata back.
    private func prepareInverseUpdateKind(_ op: EditOperation.UpdateKind) throws -> [EditOperation] {
        guard let node = nodes[op.nodeID] else {
            throw EditingError.nodeNotFound(id: op.nodeID)
        }
        let restore = prepareKindRestore(of: node)
        guard node.storing(kind: op.kind).common != node.common else { return [restore] }
        let path = NodePropertyCodec.metadataPath
        return try [restore, .setProperties(EditOperation.SetProperties(
            nodeID: op.nodeID,
            properties: [path: NodePropertyCodec.value(at: path, of: node)]
        ))]
    }

    /// The ``EditOperation/updateKind(_:)`` that gives a node the kind it has now.
    func prepareKindRestore(of node: PenNode) -> EditOperation {
        let list = children[node.id]
        let empty: EditOperation.UpdateKind.EmptyChildren? = node.kind.canHaveChildren && (list ?? []).isEmpty
            ? (list == nil ? .absent : .declared)
            : nil
        return .updateKind(EditOperation.UpdateKind(
            nodeID: node.id,
            kind: node.kind,
            emptyChildren: empty
        ))
    }

    /// Inverse of setProperties: write back the prior value of each key it names.
    ///
    /// An unknown key throws here rather than at apply time, so an undo stack is
    /// never handed an inverse that cannot be replayed.
    private func prepareInverseSetProperties(_ op: EditOperation.SetProperties) throws -> EditOperation {
        guard let node = nodes[op.nodeID] else {
            throw EditingError.nodeNotFound(id: op.nodeID)
        }
        var priorValues: [String: AnyCodable] = [:]
        for path in op.properties.keys {
            priorValues[path] = try NodePropertyCodec.value(at: path, of: node)
        }
        // A write may store into metadata under a path that does not name it — a dash
        // among a ref's root overrides — and writing the named paths back would leave it.
        let metadataPath = NodePropertyCodec.metadataPath
        if let patched = try? NodePropertyCodec.setting(op.properties, on: node),
           patched.common.metadata != node.common.metadata,
           let restored = try? NodePropertyCodec.setting(priorValues, on: patched),
           restored.common.metadata != node.common.metadata
        {
            priorValues = priorValues.filter { !NodePropertyCodec.writesMetadata(at: $0.key, on: node.kind) }
            priorValues[metadataPath] = try NodePropertyCodec.value(at: metadataPath, of: node)
        }
        return .setProperties(EditOperation.SetProperties(
            nodeID: op.nodeID,
            properties: priorValues
        ))
    }
}

// MARK: - Component Inverses

extension EditableDocument {
    /// Inverse of overrideDescendant: restore the entry exactly as it stood.
    ///
    /// Restoring the old values is only half of it: a write that *added* a key leaves
    /// one the old map never had, so the inverse unsets whatever the operation brought
    /// in. Without that, undoing `override fontSize=18` on a descendant that had no
    /// `fontSize` left the 18 behind.
    private func prepareInverseOverrideDescendant(_ op: EditOperation.OverrideDescendant) throws -> EditOperation {
        guard let node = nodes[op.refNodeID] else {
            throw EditingError.nodeNotFound(id: op.refNodeID)
        }
        guard case let .ref(refData) = node.kind else {
            throw EditingError.notARefNode(id: op.refNodeID)
        }

        let oldProperties = refData.descendants?[op.descendantID]?.properties ?? [:]
        return .overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: op.refNodeID,
            descendantID: op.descendantID,
            properties: oldProperties,
            unset: Self.keysAdded(by: op.properties, to: oldProperties)
        ))
    }

    /// Inverse of overrideRoot: restore the ref's root overrides exactly as they stood,
    /// and the ref metadata entries of the Woodcase-owned keys the edit names.
    private func prepareInverseOverrideRoot(_ op: EditOperation.OverrideRoot) throws -> EditOperation {
        guard let node = nodes[op.refNodeID] else {
            throw EditingError.nodeNotFound(id: op.refNodeID)
        }
        guard case let .ref(refData) = node.kind else {
            throw EditingError.notARefNode(id: op.refNodeID)
        }

        let oldProperties = Self.restorableRootOverrides(for: op, refData: refData, common: node.common)
        return .overrideRoot(EditOperation.OverrideRoot(
            refNodeID: op.refNodeID,
            properties: oldProperties,
            unset: Self.keysAdded(by: op.properties, to: oldProperties)
        ))
    }

    /// The keys a write would introduce that the map does not already carry.
    ///
    /// - Parameters:
    ///   - properties: The keys the write assigns.
    ///   - existing: The map as it stands.
    /// - Returns: The keys an inverse has to remove, sorted so the operation compares
    ///   equal to itself however the dictionary happened to be ordered.
    private static func keysAdded(
        by properties: [String: AnyCodable],
        to existing: [String: AnyCodable]
    ) -> [String] {
        properties.keys.filter { existing[$0] == nil }.sorted()
    }
}

// MARK: - Variable Inverses

extension EditableDocument {
    private func prepareInverseAddVariable(_ op: EditOperation.AddVariable) -> EditOperation {
        .removeVariable(EditOperation.RemoveVariable(name: op.name))
    }

    private func prepareInverseUpdateVariable(_ op: EditOperation.UpdateVariable) throws -> EditOperation {
        guard let oldVar = variables?[op.name] else {
            throw EditingError.variableNotFound(name: op.name)
        }
        return .updateVariable(EditOperation.UpdateVariable(name: op.name, variable: oldVar))
    }

    private func prepareInverseRemoveVariable(_ op: EditOperation.RemoveVariable) throws -> EditOperation {
        guard let oldVar = variables?[op.name] else {
            throw EditingError.variableNotFound(name: op.name)
        }
        return .addVariable(EditOperation.AddVariable(name: op.name, variable: oldVar))
    }
}

// MARK: - Import Inverses

extension EditableDocument {
    private func prepareInverseAddImport(_ op: EditOperation.AddImport) -> EditOperation {
        .removeImport(EditOperation.RemoveImport(alias: op.alias))
    }

    private func prepareInverseUpdateImport(_ op: EditOperation.UpdateImport) throws -> EditOperation {
        guard let oldPath = imports?[op.alias] else {
            throw EditingError.importNotFound(alias: op.alias)
        }
        return .updateImport(EditOperation.UpdateImport(alias: op.alias, path: oldPath))
    }

    private func prepareInverseRemoveImport(_ op: EditOperation.RemoveImport) throws -> EditOperation {
        guard let oldPath = imports?[op.alias] else {
            throw EditingError.importNotFound(alias: op.alias)
        }
        return .addImport(EditOperation.AddImport(alias: op.alias, path: oldPath))
    }
}

// MARK: - Theme Inverses

extension EditableDocument {
    private func prepareInverseAddThemeAxis(_ op: EditOperation.AddThemeAxis) -> EditOperation {
        .removeThemeAxis(EditOperation.RemoveThemeAxis(name: op.name))
    }

    private func prepareInverseUpdateThemeAxis(_ op: EditOperation.UpdateThemeAxis) throws -> EditOperation {
        guard let oldOptions = themes?[op.name] else {
            throw EditingError.themeAxisNotFound(name: op.name)
        }
        return .updateThemeAxis(EditOperation.UpdateThemeAxis(name: op.name, options: oldOptions))
    }

    private func prepareInverseRemoveThemeAxis(_ op: EditOperation.RemoveThemeAxis) throws -> EditOperation {
        guard let oldOptions = themes?[op.name] else {
            throw EditingError.themeAxisNotFound(name: op.name)
        }
        return .addThemeAxis(EditOperation.AddThemeAxis(name: op.name, options: oldOptions))
    }
}
