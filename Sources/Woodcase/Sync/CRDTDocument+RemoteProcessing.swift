//
//  CRDTDocument+RemoteProcessing.swift
//  Woodcase
//

import Foundation

extension CRDTDocument {
    // MARK: - Remote processing helpers

    func processRemoteSetProperty(_ p: CRDTOperation.SetProperty, timestamp: Timestamp, document: EditableDocument) -> [DocumentMutation]? {
        // A write to a deleted node is kept for its return (see CRDTDocument+Existence),
        // as is one to an id a newer create made a page.
        guard !tombstones.contains(p.nodeID), !isPage(p.nodeID) else {
            keepDormant(p, at: timestamp)
            return nil
        }
        guard let node = document.nodes[p.nodeID] else { return nil }
        // The create that brought the node into being wrote every property it carries.
        guard postdatesExistence(of: p.nodeID, at: timestamp) else { return nil }

        if propertyMaps[p.nodeID] == nil {
            propertyMaps[p.nodeID] = LWWPropertyMap()
        }

        guard propertyMaps[p.nodeID]!.shouldAccept(property: p.property, at: timestamp) else { return nil }
        guard let written = writing(p.property, value: p.value, to: node) else {
            // A concurrent retype left the node a type that cannot take the write. It is
            // kept, as for a deleted node, for a type that can.
            keepDormant(p, at: timestamp)
            return [.setNode(node)]
        }
        propertyMaps[p.nodeID]!.record(property: p.property, at: timestamp)

        return [.setNode(written)]
    }

    func processRemoteListInsert(_ p: CRDTOperation.ListInsert) -> [DocumentMutation]? {
        if childrenLists[p.listID] == nil {
            childrenLists[p.listID] = RGAList<String>()
        }
        childrenLists[p.listID]?.insert(p.elementID, after: p.afterPositionID, timestamp: p.positionTimestamp)

        return [listMutation(p.listID)]
    }

    func processRemoteListDelete(_ p: CRDTOperation.ListDelete) -> [DocumentMutation]? {
        childrenLists[p.listID]?.delete(positionID: p.positionID)

        return [listMutation(p.listID)]
    }

    func processRemoteListMove(_ p: CRDTOperation.ListMove) -> [DocumentMutation]? {
        // Look up the element value before tombstoning
        guard let element = childrenLists[p.sourceListID]?.value(at: p.positionID) else {
            return nil
        }

        // Tombstone in source
        childrenLists[p.sourceListID]?.delete(positionID: p.positionID)

        // Insert into target
        if childrenLists[p.targetListID] == nil {
            childrenLists[p.targetListID] = RGAList<String>()
        }
        childrenLists[p.targetListID]?.insert(element, after: p.afterPositionID, timestamp: p.newPositionTimestamp)

        return [listMutation(p.sourceListID), listMutation(p.targetListID)]
    }

    /// What a written list means to the flat store: the pages' order, or the children of
    /// a parent or a page.
    private func listMutation(_ listID: String) -> DocumentMutation {
        guard listID != Self.rootListID else { return .settlePages }
        return .setChildren(parentID: listID, childIDs: childrenLists[listID]?.elements ?? [])
    }

    func processRemoteTreeMove(_ p: CRDTOperation.TreeMove, timestamp: Timestamp, document: EditableDocument) -> [DocumentMutation]? {
        let oldParentMap = treeMove.parentMap

        // Always let the tree CRDT process the move — all replicas must see the
        // same operations to converge. Tombstone handling is applied to the mutations,
        // not to the tree CRDT input.
        treeMove.applyMove(TreeMoveCRDT.MoveOp(
            timestamp: timestamp,
            nodeID: p.nodeID,
            newParentID: p.newParentID
        ))
        // The move declares the list it names, whether or not it wins.
        let declaration = p.newParentID.flatMap {
            recordChildListDeclaration(.declared, of: $0, at: timestamp)
        }

        var mutations = placementMutations(since: oldParentMap, document: document)

        // The register is written for any id; the flat store hears of it only for a
        // container it holds.
        if let declaration, Self.reachesContainer(declaration, in: document) {
            mutations.append(declaration)
        }
        return mutations.isEmpty ? nil : mutations
    }

    /// The placements a replica's tree changed, as mutations: a tree move may replay
    /// the whole log and change parents no operation in hand names.
    ///
    /// - Parameters:
    ///   - oldParentMap: The tree's parents before the move.
    ///   - excluded: A node whose place the caller writes itself.
    ///   - document: The flat store.
    /// - Returns: One mutation per node whose parent changed.
    func placementMutations(
        since oldParentMap: [String: String?], except excluded: String? = nil, document: EditableDocument
    ) -> [DocumentMutation] {
        let newParentMap = treeMove.parentMap
        // Distinguish "not in old map" (new to tree CRDT) from "in old map with nil".
        let changed = newParentMap.keys.filter { nodeID in
            nodeID != excluded
                && (oldParentMap.index(forKey: nodeID) == nil || oldParentMap[nodeID] != newParentMap[nodeID])
        }
        // Shallowest first in the new tree: each node's new ancestors are linked before
        // it, so the flat store passes through no loop on the way.
        let ordered = changed
            .map { (depth: treeMove.depth(of: $0), nodeID: $0) }
            .sorted { ($0.depth, $0.nodeID) < ($1.depth, $1.nodeID) }

        var mutations: [DocumentMutation] = []
        for (_, nodeID) in ordered {
            // A page is never a child, whatever a peer's move says.
            guard !isPage(nodeID) else { continue }
            // A node the flat store does not hold takes no place, but the nodes the tree
            // puts under it read theirs through it: the page they settle on may change.
            guard !tombstones.contains(nodeID), document.nodes[nodeID] != nil else {
                if document.pages.count > 1 {
                    mutations.append(.unsettle(nodeID: nodeID))
                }
                continue
            }
            if let newParent = newParentMap[nodeID] ?? nil, !tombstones.contains(newParent) {
                mutations.append(.setParent(nodeID: nodeID, parentID: newParent))
            } else {
                // New parent is nil or tombstoned: the reconciliation places it.
                mutations.append(.setParent(nodeID: nodeID, parentID: nil))
            }
        }
        return mutations
    }

    func processRemoteCreateNode(
        _ p: CRDTOperation.CreateNode, timestamp: Timestamp, document: EditableDocument
    ) -> [DocumentMutation]? {
        let strippedNode = PenNode(
            id: p.node.id, common: p.node.common, kind: p.node.kind.withEmptyChildren(), extras: p.node.extras
        )

        // Register in tree move CRDT so all peers converge on the initial parent.
        // This uses the CRDTOperation's id, which is the same timestamp the sender
        // used when processing locally — ensuring tree CRDT state converges. Every
        // create's move is taken, whether or not the create wins the node's existence
        // register, so every replica's tree sees the same moves.
        let oldParentMap = treeMove.parentMap
        let placed = treeMove.applyMove(TreeMoveCRDT.MoveOp(
            timestamp: timestamp,
            nodeID: p.node.id,
            newParentID: p.parentID
        ))

        // Every create writes the declarations it carries, winning or not, so every
        // replica's registers see the same writes.
        let declarations = recordCreateDeclarations(of: p.node, under: p.parentID, at: timestamp)

        // Every create writes the id's kind register; one that takes the id from a page
        // changes which pages show.
        let wasPage = isPage(p.node.id)
        recordKind(.node, of: p.node.id, at: timestamp)
        let pages: [DocumentMutation] = wasPage ? [.settlePages] : []
        let wins = postdatesExistence(of: p.node.id, at: timestamp)
        // The winner's own place is written below.
        let others = placementMutations(since: oldParentMap, except: wins ? p.node.id : nil, document: document)

        // A create older than the id's latest create or delete loses to it.
        guard wins else {
            let held = pages + others + declarations.filter { Self.reachesContainer($0, in: document) }
            return held.isEmpty ? nil : held
        }
        let held = tombstones.contains(p.node.id) ? nil : document.nodes[p.node.id]
        recordExistence(of: p.node.id, alive: true, at: timestamp, holding: held)

        var mutations: [DocumentMutation] = pages + [.setNode(applyingDormantWrites(to: strippedNode))]

        // A placed node's parent link is written even when it is the root: a winning
        // create may target a node this replica already holds under another parent. A
        // deleted parent reads as the root until the reconciliation places the node, so
        // that nothing a concurrent peer created or moved is cascaded away. A parent the
        // tree refused (the node itself, or one of its descendants) is never written:
        // a node the tree does not place keeps its flat-store parent, so writing it
        // would close a parent cycle in the flat store.
        if placed {
            let parentID = p.parentID.flatMap { tombstones.contains($0) ? nil : $0 }
            mutations.append(.setParent(nodeID: p.node.id, parentID: parentID))
        }

        return mutations + others + declarations
    }

    func processRemoteDeleteNode(
        _ p: CRDTOperation.DeleteNode, timestamp: Timestamp, document: EditableDocument
    ) -> [DocumentMutation]? {
        processRemoteDelete(of: p.nodeID, at: timestamp, document: document)
    }

    /// Generic remote LWW handler: checks timestamp, records if accepted, returns mutation.
    func processRemoteDocumentLWW(
        key: String,
        timestamp: Timestamp,
        timestamps: inout [String: Timestamp],
        mutation: DocumentMutation
    ) -> [DocumentMutation]? {
        if let existing = timestamps[key], existing >= timestamp {
            return nil
        }
        timestamps[key] = timestamp
        return [mutation]
    }

    func processRemoteSetVariable(_ p: CRDTOperation.SetVariable, timestamp: Timestamp) -> [DocumentMutation]? {
        processRemoteDocumentLWW(key: p.name, timestamp: timestamp, timestamps: &variableTimestamps, mutation: .setVariable(name: p.name, variable: p.variable))
    }

    func processRemoteRemoveVariable(_ p: CRDTOperation.RemoveVariable, timestamp: Timestamp) -> [DocumentMutation]? {
        processRemoteDocumentLWW(key: p.name, timestamp: timestamp, timestamps: &variableTimestamps, mutation: .removeVariable(name: p.name))
    }

    func processRemoteSetImport(_ p: CRDTOperation.SetImport, timestamp: Timestamp) -> [DocumentMutation]? {
        processRemoteDocumentLWW(key: p.alias, timestamp: timestamp, timestamps: &importTimestamps, mutation: .setImport(alias: p.alias, path: p.path))
    }

    func processRemoteRemoveImport(_ p: CRDTOperation.RemoveImport, timestamp: Timestamp) -> [DocumentMutation]? {
        processRemoteDocumentLWW(key: p.alias, timestamp: timestamp, timestamps: &importTimestamps, mutation: .removeImport(alias: p.alias))
    }

    func processRemoteSetThemeAxis(_ p: CRDTOperation.SetThemeAxis, timestamp: Timestamp) -> [DocumentMutation]? {
        processRemoteDocumentLWW(key: p.name, timestamp: timestamp, timestamps: &themeTimestamps, mutation: .setThemeAxis(name: p.name, options: p.options))
    }

    func processRemoteRemoveThemeAxis(_ p: CRDTOperation.RemoveThemeAxis, timestamp: Timestamp) -> [DocumentMutation]? {
        processRemoteDocumentLWW(key: p.name, timestamp: timestamp, timestamps: &themeTimestamps, mutation: .removeThemeAxis(name: p.name))
    }
}
