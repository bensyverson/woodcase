//
//  EditableDocument+DocumentMutation.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Applies a single ``DocumentMutation`` to the flat store.
    ///
    /// This is the bridge between the CRDT layer's conflict resolution output
    /// and the observable flat store. Each mutation case maps directly to
    /// a flat store update.
    ///
    /// It is also the choke point for remote editing — nothing a peer sends reaches
    /// the flat store except as a ``DocumentMutation`` — so the caches'
    /// invalidation rule wraps it, the way ``apply(_:)`` wraps the local path. A
    /// mutation that places a node — creates, removes or reparents it, or reorders a
    /// list — names its layout scope the way a local insert, move or delete does
    /// (``invalidatingLayout(structurallyTouching:_:)``): the spines it touches, so a
    /// collaborator's one-node insert lays out its board's spine, not the document.
    func applyMutation(_ mutation: DocumentMutation) {
        invalidatingCaches(touching: subjects(of: mutation)) {
            guard let placed = structuralLayoutSubjects(of: mutation) else {
                return applyMutationToStore(mutation)
            }
            invalidatingLayout(structurallyTouching: placed) {
                applyMutationToStore(mutation)
            }
        }
    }

    /// The nodes whose placement a mutation changes, for the layout scope: `nil` for a
    /// mutation that places nothing.
    ///
    /// A created node's parent link arrives as its own `setParent`, and a removed one's
    /// spine is read before it goes, so each mutation names only its own nodes. A root
    /// reordering names none: top-level boards lay out independently of their order.
    ///
    /// - Parameter mutation: The mutation about to be applied.
    /// - Returns: The nodes to scope, or `nil`.
    private func structuralLayoutSubjects(of mutation: DocumentMutation) -> [String]? {
        switch mutation {
        case let .setNode(node):
            nodes[node.id] == nil ? [node.id] : nil
        case let .removeNode(nodeID), let .removeParent(nodeID):
            [nodeID]
        case let .setParent(nodeID, parentID):
            [nodeID] + [parentID].compactMap(\.self)
        case let .setChildren(parentID, _):
            [parentID].compactMap(\.self)
        case .settlePages, .unsettle, .declareChildren, .setVariable, .removeVariable, .setImport, .removeImport,
             .setThemeAxis, .removeThemeAxis, .setDocumentProperty:
            nil
        }
    }

    /// Writes one mutation into the flat store. Call ``applyMutation(_:)`` instead —
    /// it is what keeps the expansion and revision caches in step.
    ///
    /// - Parameter mutation: The mutation to write.
    private func applyMutationToStore(_ mutation: DocumentMutation) {
        switch mutation {
        case let .setNode(node):
            // Categorize the change for layout cache invalidation
            if let oldNode = nodes[node.id] {
                let commonCategory = ChangeCategory.categorize(oldCommon: oldNode.common, newCommon: node.common)
                let kindCategory = ChangeCategory.categorize(oldKind: oldNode.kind, newKind: node.kind.withEmptyChildren())
                let category = ChangeCategory.merge(commonCategory, kindCategory)
                if let category {
                    invalidateLayoutCache(
                        for: node.id, category: category, subtree: oldNode.common.theme != node.common.theme
                    )
                }
            }
            // A new node's layout scope is named by ``applyMutation(_:)``.

            nodes[node.id] = node
            updateComponentRegistry(for: node.id)

        case let .removeNode(nodeID):
            componentRegistry[nodeID] = nil
            nodes[nodeID] = nil
            children[nodeID] = nil
            // A parent left with no children keeps its declared empty array.
            if let parentID = parents[nodeID] {
                children[parentID]?.removeAll { $0 == nodeID }
            } else {
                removeRoot(nodeID)
            }

        case let .setChildren(parentID, childIDs):
            let pageID = parentID.map { pageIndex(of: $0) == nil ? nil : $0 } ?? firstPageID
            if let pageID {
                // A list orders a page's boards and brings it none that stand elsewhere:
                // which page a node is on is its placement's to say.
                let listed = members(of: childIDs, under: nil).filter { (rootPages[$0] ?? pageID) == pageID }
                let others = rootIDs(onPage: pageID).filter { !listed.contains($0) }
                setRoots(listed + others, onPage: pageID)
            } else if let parentID {
                let held = members(of: childIDs, under: parentID)
                // An emptied list stays declared; one that was never declared stays absent.
                if !held.isEmpty || children[parentID] != nil {
                    children[parentID] = held
                }
            }

        case .settlePages:
            var unused = FlatStoreJournal()
            settlePageList(journal: &unused)

        case .unsettle:
            break

        case let .setParent(nodeID, requested):
            let pageID = requested.flatMap { pageIndex(of: $0) == nil ? nil : $0 }
            let parentID = requested.flatMap { pageID != nil || closesLoop($0, over: nodeID) ? nil : $0 }
            // Remove from old parent first
            if let oldParentID = parents[nodeID] {
                children[oldParentID]?.removeAll { $0 == nodeID }
            } else if rootPages[nodeID] != nil {
                removeRoot(nodeID)
            }

            // Update parent pointer and add to new parent's children
            if let parentID {
                parents[nodeID] = parentID
                if children[parentID] == nil {
                    children[parentID] = [nodeID]
                } else if !children[parentID]!.contains(nodeID) {
                    children[parentID]!.append(nodeID)
                }
            } else if let pageID {
                parents[nodeID] = nil
                addRoot(nodeID, toPage: pageID)
            } else {
                // Moving to the top level, on a page yet to be settled
                parents[nodeID] = nil
                if rootPages[nodeID] == nil {
                    addRoot(nodeID, toPage: nil)
                }
            }

        case let .removeParent(nodeID):
            parents[nodeID] = nil

        case let .setVariable(name, variable):
            if variables == nil {
                variables = [:]
            }
            variables?[name] = variable

        case let .removeVariable(name):
            variables?[name] = nil
            if variables?.isEmpty == true {
                variables = nil
            }

        case let .setImport(alias, path):
            if imports == nil {
                imports = [:]
            }
            imports?[alias] = path

        case let .removeImport(alias):
            imports?[alias] = nil
            if imports?.isEmpty == true {
                imports = nil
            }

        case let .setThemeAxis(name, options):
            if themes == nil {
                themes = [:]
            }
            themes?[name] = options

        case let .removeThemeAxis(name):
            themes?[name] = nil
            if themes?.isEmpty == true {
                themes = nil
            }

        case let .setDocumentProperty(key, value):
            // A write this replica cannot take — leaving out a table a concurrent write
            // has filled — leaves the root as it is, as a refused local patch would.
            try? applySetDocumentProperties(EditOperation.SetDocumentProperties(properties: [key: value]))

        case let .declareChildren(nodeID, emptyChildren):
            guard nodes[nodeID]?.kind.canHaveChildren == true, (children[nodeID] ?? []).isEmpty else { return }
            children[nodeID] = emptyChildren == .declared ? [] : nil
        }
    }

    /// The ids of a list this store can hold under a parent: those it has whose parent
    /// link names it, each once.
    ///
    /// A replicated list keeps entries for nodes the tree places elsewhere, among them
    /// a move the tree refused as a loop. Writing one would list a node twice, or under
    /// its own descendant.
    private func members(of childIDs: [String], under parentID: String?) -> [String] {
        var seen: Set<String> = []
        return childIDs.filter { nodes[$0] != nil && parents[$0] == parentID && seen.insert($0).inserted }
    }

    /// Whether linking a node under a parent would close a loop in ``parents``. Such a
    /// node waits at the root for the reconciliation to place it.
    private func closesLoop(_ parentID: String, over nodeID: String) -> Bool {
        parentID == nodeID || isDescendant(parentID, of: nodeID)
    }
}
