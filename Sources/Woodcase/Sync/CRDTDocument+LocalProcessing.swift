//
//  CRDTDocument+LocalProcessing.swift
//  Woodcase
//

import Foundation

extension CRDTDocument {
    // MARK: - Local operation processing

    /// Logs a local operation and returns it. It depends on any of this replica's own
    /// operations still held (see ``latestHeldOwnTime``), so peers apply them first.
    func makeOp(_ payload: CRDTOperation.Payload) -> CRDTOperation {
        operationLog.appendLocal(payload: payload, following: latestHeldOwnTime)
    }

    /// Generates a position timestamp for RGA inserts from the operation log's clock.
    ///
    /// This ensures all timestamps come from a single source, avoiding divergence
    /// between the position timestamps and operation IDs.
    func nextPositionTimestamp() -> Timestamp {
        Timestamp(time: operationLog.clock.tick(), peerID: peerID)
    }

    func processLocalInsert(_ op: EditOperation.InsertNode, document: EditableDocument) -> [CRDTOperation] {
        // Don't create CRDT ops for duplicate node IDs
        guard document.nodes[op.node.id] == nil else { return [] }
        var ops: [CRDTOperation] = []

        // Collect all nodes in the subtree
        let allNodes = collectNodes(in: op.node)

        for node in allNodes {
            let parentID: String? = if node.id == op.node.id {
                op.parentID
            } else {
                // Find the parent within the subtree
                findParentInSubtree(of: node.id, in: op.node)
            }

            // Stripped of its child nodes, but not of whether it declares a list: the
            // receiver records that declaration as this replica does.
            let strippedNode = PenNode(
                id: node.id, common: node.common,
                kind: node.kind.withChildren(node.kind.declaredChildIDs == nil ? nil : []),
                extras: node.extras
            )
            // A node created again under a deleted id — an undone delete — may still have
            // live list entries a concurrent create left behind; they go first, so the
            // node lands only where this insert puts it.
            if tombstones.contains(node.id) {
                for (listID, posID) in findAllEntries(for: node.id) {
                    childrenLists[listID]?.delete(positionID: posID)
                    ops.append(makeOp(.listDelete(CRDTOperation.ListDelete(listID: listID, positionID: posID))))
                }
            }
            let createOp = makeOp(.createNode(CRDTOperation.CreateNode(node: strippedNode.inStoredForm(), parentID: parentID)))
            ops.append(createOp)
            // Newer than every write this replica has seen, so it wins the node's
            // existence register and every write kept for it.
            recordExistence(of: node.id, alive: true, at: createOp.id, holding: nil)
            recordCreateDeclarations(of: strippedNode, under: parentID, at: createOp.id)

            // Register in tree move CRDT so all peers converge on the initial parent
            treeMove.applyMove(TreeMoveCRDT.MoveOp(
                timestamp: createOp.id,
                nodeID: node.id,
                newParentID: parentID
            ))

            // Add to the appropriate children list
            let listID = parentID ?? Self.rootListID
            if childrenLists[listID] == nil {
                childrenLists[listID] = RGAList<String>()
            }

            let afterPos: PositionID?
            if node.id == op.node.id, let index = op.index {
                // Index 0 is the head of the list.
                afterPos = index > 0 ? childrenLists[listID]?.positionID(atIndex: index - 1) : nil
            } else {
                // No index, or a child within the subtree: append after the last element
                let count = childrenLists[listID]?.count ?? 0
                afterPos = count > 0 ? childrenLists[listID]?.positionID(atIndex: count - 1) : nil
            }

            let insertTimestamp = nextPositionTimestamp()
            childrenLists[listID]?.insert(node.id, after: afterPos, timestamp: insertTimestamp)

            ops.append(makeOp(.listInsert(CRDTOperation.ListInsert(
                listID: listID,
                elementID: node.id,
                afterPositionID: afterPos,
                positionTimestamp: insertTimestamp
            ))))
        }

        return ops
    }

    func processLocalDelete(_ op: EditOperation.DeleteNode, document: EditableDocument) -> [CRDTOperation] {
        guard document.nodes[op.nodeID] != nil else { return [] }
        var ops: [CRDTOperation] = []

        // Collect all descendants
        let allIDs = collectDescendants(of: op.nodeID, document: document)

        for nodeID in allIDs {
            let deleteOp = makeOp(.deleteNode(CRDTOperation.DeleteNode(nodeID: nodeID)))
            ops.append(deleteOp)
            // Newer than every write this replica has seen, so nothing it holds is kept.
            recordExistence(of: nodeID, alive: false, at: deleteOp.id, holding: nil)

            // Remove from all RGA lists. A node can have live entries in multiple
            // lists due to concurrent moves. Tombstone all of them so remote peers
            // converge on the same tombstone state.
            for (listID, posID) in findAllEntries(for: nodeID) {
                childrenLists[listID]?.delete(positionID: posID)
                ops.append(makeOp(.listDelete(CRDTOperation.ListDelete(
                    listID: listID,
                    positionID: posID
                ))))
            }
        }

        return ops
    }

    func processLocalMove(_ op: EditOperation.MoveNode, document: EditableDocument) -> [CRDTOperation] {
        guard document.nodes[op.nodeID] != nil else { return [] }
        var ops: [CRDTOperation] = []

        // Tree move — create the CRDTOp first so the local tree move uses
        // the same timestamp that remote peers will see (the operation's id).
        let treeMoveOp = makeOp(.treeMove(CRDTOperation.TreeMove(
            nodeID: op.nodeID,
            newParentID: op.newParentID
        )))
        let accepted = treeMove.applyMove(TreeMoveCRDT.MoveOp(
            timestamp: treeMoveOp.id,
            nodeID: op.nodeID,
            newParentID: op.newParentID
        ))
        ops.append(treeMoveOp)
        // A move declares the list it names, accepted or not, as every replica does.
        if let newParentID = op.newParentID {
            recordChildListDeclaration(.declared, of: newParentID, at: treeMoveOp.id)
        }

        // If tree CRDT rejected the move (e.g. cycle), don't modify RGA lists.
        // The treeMove op is still sent for convergence during log rebuilds.
        guard accepted else { return ops }

        // Use tree CRDT parentMap as source of truth for the old parent
        let expectedOldListID: String = (treeMove.parentMap[op.nodeID] ?? nil) ?? Self.rootListID
        let oldEntry: (listID: String, positionID: PositionID)? = if let posID = findPositionID(for: op.nodeID, in: childrenLists[expectedOldListID] ?? RGAList<String>()) {
            (expectedOldListID, posID)
        } else {
            // Tree CRDT disagrees with RGA — search all lists
            findAllEntries(for: op.nodeID).first
        }

        // Determine new list and insertion position
        let newListID = op.newParentID ?? Self.rootListID
        if childrenLists[newListID] == nil {
            childrenLists[newListID] = RGAList<String>()
        }

        let afterPos: PositionID?
        if let index = op.index, index > 0 {
            afterPos = childrenLists[newListID]?.positionID(atIndex: index - 1)
        } else if op.index == nil {
            let count = childrenLists[newListID]?.count ?? 0
            afterPos = count > 0 ? childrenLists[newListID]?.positionID(atIndex: count - 1) : nil
        } else {
            afterPos = nil
        }

        let insertTs = nextPositionTimestamp()

        // Apply locally: tombstone source, insert into target
        if let (oldListID, posID) = oldEntry {
            childrenLists[oldListID]?.delete(positionID: posID)

            // Emit a single atomic listMove op
            ops.append(makeOp(.listMove(CRDTOperation.ListMove(
                sourceListID: oldListID,
                targetListID: newListID,
                positionID: posID,
                afterPositionID: afterPos,
                newPositionTimestamp: insertTs
            ))))
        }

        childrenLists[newListID]?.insert(op.nodeID, after: afterPos, timestamp: insertTs)

        return ops
    }

    func processLocalUpdateCommon(_ op: EditOperation.UpdateCommon, document: EditableDocument) -> [CRDTOperation] {
        guard let node = document.nodes[op.nodeID] else { return [] }

        // What this replica stores, which is what a peer has to land on.
        let common = node.storing(common: op.common).common
        let changedProps = PropertyDiff.diffCommon(old: node.common, new: common)
        var ops: [CRDTOperation] = []

        for property in changedProps.sorted() {
            if property == NodePropertyCodec.metadataPath {
                ops += processLocalMetadata(nodeID: op.nodeID, from: node.common.metadata, to: common.metadata)
                continue
            }
            let value = extractCommonValue(property: property, from: common)
            let crdtOp = makeOp(.setProperty(CRDTOperation.SetProperty(
                nodeID: op.nodeID,
                property: property,
                value: value
            )))
            ops.append(crdtOp)

            // Record in property map
            if propertyMaps[op.nodeID] == nil {
                propertyMaps[op.nodeID] = LWWPropertyMap()
            }
            propertyMaps[op.nodeID]?.record(property: property, at: crdtOp.id)
        }

        return ops
    }

    func processLocalUpdateKind(_ op: EditOperation.UpdateKind, document: EditableDocument) -> [CRDTOperation] {
        guard let node = document.nodes[op.nodeID] else { return [] }
        // A type change has no register to write: it replaces the node under its id.
        if Self.isRetype(op, of: node) {
            return processLocalReplacement(op, of: node, document: document)
        }

        // What this replica stores, which is what a peer has to land on: a dash the
        // operation names among a ref's overrides is moved before it is held.
        let stored = node.storing(kind: op.kind)
        let changedProps = PropertyDiff.diffKind(old: node.kind, new: stored.kind)
        var ops = processLocalMetadata(nodeID: op.nodeID, from: node.common.metadata, to: stored.common.metadata)
        // A ref's override maps replicate entry by entry, never whole.
        ops += processLocalOverrideEntries(nodeID: op.nodeID, from: node.kind, to: stored.kind)
        ops += processLocalDeclareChildren(op, document: document)

        for property in changedProps where !Self.isReplicatedByEntry(property, from: node.kind, to: stored.kind) {
            let value = extractKindValue(property: property, from: stored.kind)
            let crdtOp = makeOp(.setProperty(CRDTOperation.SetProperty(
                nodeID: op.nodeID,
                property: property,
                value: value
            )))
            ops.append(crdtOp)

            if propertyMaps[op.nodeID] == nil {
                propertyMaps[op.nodeID] = LWWPropertyMap()
            }
            propertyMaps[op.nodeID]?.record(property: property, at: crdtOp.id)
        }

        return ops
    }

    /// Emits one LWW ``CRDTOperation/SetProperty`` per path a patch names.
    ///
    /// ``EditableDocument/applyLocal(_:)`` has already refused a patch with an unknown
    /// key or a bad value before this is called. The resolve below is belt and braces
    /// for any other caller: a patch that will not resolve emits nothing rather than
    /// a half-replicated trail.
    func processLocalSetProperties(_ op: EditOperation.SetProperties, document: EditableDocument) -> [CRDTOperation] {
        guard let node = document.nodes[op.nodeID] else { return [] }

        // Resolve the whole patch before emitting anything, so a rejected patch
        // leaves no half-replicated trail.
        guard let patched = try? NodePropertyCodec.setting(op.properties, on: node) else { return [] }

        var ops: [CRDTOperation] = []
        // A node's extras replicate as one register, never key by key: a per-key write
        // racing a whole-register write would leave peers disagreeing on which won.
        // So `extras.<key>` paths become one write of the patched register.
        if op.properties.keys.contains(where: NodePropertyCodec.isExtrasPath), patched.extras != node.extras {
            ops.append(contentsOf: processLocalSetExtras(nodeID: op.nodeID, extras: patched.extras))
        }
        // Metadata replicates per entry, and a natural path (`kind.blendMode`) is one of its
        // entries, so either kind of write emits the entries the patch changed, once.
        // So is a `kind.effects` whose shadows name spreads, which are stored in metadata.
        // A `kind.rootOverrides` naming a Woodcase key moves it there too.
        let writesMetadata = op.properties.keys.contains { NodePropertyCodec.writesMetadata(at: $0, on: node.kind) }
            || NodePropertyCodec.writesNamedSpread(op.properties, on: node.kind)
            || patched.common.metadata != node.common.metadata
        if writesMetadata {
            ops += processLocalMetadata(nodeID: op.nodeID, from: node.common.metadata, to: patched.common.metadata)
        }
        // So do a ref's override maps, entry by entry.
        ops += processLocalOverrideEntries(nodeID: op.nodeID, from: node.kind, to: patched.kind)
        for (path, value) in op.orderedProperties where !NodePropertyCodec.isExtrasPath(path) {
            if NodePropertyCodec.writesMetadata(at: path, on: node.kind) {
                continue
            }
            if Self.isReplicatedByEntry(path, from: node.kind, to: patched.kind) {
                continue
            }
            let normalized = (try? NodePropertyCodec.value(at: path, of: patched)) ?? value
            let crdtOp = makeOp(.setProperty(CRDTOperation.SetProperty(
                nodeID: op.nodeID,
                property: path,
                value: normalized
            )))
            ops.append(crdtOp)

            if propertyMaps[op.nodeID] == nil {
                propertyMaps[op.nodeID] = LWWPropertyMap()
            }
            propertyMaps[op.nodeID]?.record(property: path, at: crdtOp.id)
        }

        return ops
    }

    func processLocalOverrideDescendant(
        _ op: EditOperation.OverrideDescendant,
        document: EditableDocument
    ) -> [CRDTOperation] {
        guard let node = document.nodes[op.refNodeID], case var .ref(refData) = node.kind else { return [] }

        // Merge the override into the ref's descendants, then drop what it unsets
        var descendants = refData.descendants ?? [:]
        var existing = descendants[op.descendantID]?.properties ?? [:]
        let write = NodePropertyCodec.foldingNaturalOverrideKeys(op.properties, unset: op.unset, onto: existing)
        existing.merge(write.properties) { _, new in new }
        for key in write.unset {
            existing.removeValue(forKey: key)
        }
        descendants[op.descendantID] = existing.isEmpty ? nil : PenDescendantOverride(properties: existing)
        refData.descendants = descendants.isEmpty ? nil : descendants

        // Delegate to processLocalUpdateKind, which replicates the override entries it changed
        let newKind = PenNode.Kind.ref(refData)
        return processLocalUpdateKind(
            EditOperation.UpdateKind(nodeID: op.refNodeID, kind: newKind),
            document: document
        )
    }

    /// Records a root override as the ref node the document stores for it.
    ///
    /// The ref is resolved exactly as ``EditableDocument/applyLocal(_:)`` resolves it, so a
    /// Woodcase-owned key (`kind.strokeDash`, `common.locked`) that the document moves onto
    /// the ref's own `metadata.woodcase` (rule 6) replicates as those metadata entries,
    /// one per entry and sorted by path, before the `kind.rootOverrides` entries that carry
    /// the rest — one register per key, so a peer that writes one key and a peer that
    /// writes another both keep theirs.
    ///
    /// - Parameters:
    ///   - op: The root override applied locally.
    ///   - document: The document it is about to be applied to.
    /// - Returns: The operations to broadcast, empty when the node is not a live ref or
    ///   the override will not resolve.
    func processLocalOverrideRoot(
        _ op: EditOperation.OverrideRoot,
        document: EditableDocument
    ) -> [CRDTOperation] {
        guard let node = document.nodes[op.refNodeID], case .ref = node.kind,
              let overridden = try? document.overriddenNode(for: op)
        else { return [] }

        var ops = processLocalMetadata(
            nodeID: op.refNodeID, from: node.common.metadata, to: overridden.common.metadata
        )
        ops += processLocalUpdateKind(
            EditOperation.UpdateKind(nodeID: op.refNodeID, kind: overridden.kind),
            document: document
        )
        return ops
    }

    /// Generic local LWW handler: creates an op, records the timestamp, returns the op.
    func processLocalDocumentLWW(
        payload: CRDTOperation.Payload,
        key: String,
        timestamps: inout [String: Timestamp]
    ) -> [CRDTOperation] {
        let crdtOp = makeOp(payload)
        timestamps[key] = crdtOp.id
        return [crdtOp]
    }

    func processLocalSetVariable(name: String, variable: PenVariable) -> [CRDTOperation] {
        processLocalDocumentLWW(payload: .setVariable(CRDTOperation.SetVariable(name: name, variable: variable)), key: name, timestamps: &variableTimestamps)
    }

    func processLocalRemoveVariable(name: String) -> [CRDTOperation] {
        processLocalDocumentLWW(payload: .removeVariable(CRDTOperation.RemoveVariable(name: name)), key: name, timestamps: &variableTimestamps)
    }

    func processLocalSetImport(alias: String, path: String) -> [CRDTOperation] {
        processLocalDocumentLWW(payload: .setImport(CRDTOperation.SetImport(alias: alias, path: path)), key: alias, timestamps: &importTimestamps)
    }

    func processLocalRemoveImport(alias: String) -> [CRDTOperation] {
        processLocalDocumentLWW(payload: .removeImport(CRDTOperation.RemoveImport(alias: alias)), key: alias, timestamps: &importTimestamps)
    }

    func processLocalSetThemeAxis(name: String, options: [String]) -> [CRDTOperation] {
        processLocalDocumentLWW(payload: .setThemeAxis(CRDTOperation.SetThemeAxis(name: name, options: options)), key: name, timestamps: &themeTimestamps)
    }

    func processLocalRemoveThemeAxis(name: String) -> [CRDTOperation] {
        processLocalDocumentLWW(payload: .removeThemeAxis(CRDTOperation.RemoveThemeAxis(name: name)), key: name, timestamps: &themeTimestamps)
    }
}
