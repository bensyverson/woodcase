//
//  EditableDocument+PageOperations.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// The instances deleting a page would leave without their component: those on other
    /// pages, a slot fill's included, of a component the page holds. An editor asks this
    /// before it offers the delete.
    ///
    /// The set is weighed over the whole page at once, so an instance on one board of a
    /// component on another board of the same page is not in it.
    ///
    /// - Parameter pageID: The page.
    /// - Returns: The instances, a fill's by expanded address; empty for a page the
    ///   document does not hold.
    func strandedInstances(deletingPage pageID: String) -> [String] {
        strandedInstances(removing: Set(rootIDs(onPage: pageID).flatMap(descendantIDs(of:))))
    }

    /// Deletes a page and every node on it, detaching the instances it would strand when
    /// the operation says to.
    ///
    /// - Parameter op: The delete.
    /// - Returns: One result per instance detached.
    /// - Throws: ``EditingError/pageNotFound(id:)``, ``EditingError/lastPage(id:)`` or
    ///   ``EditingError/componentHasInstances(componentID:instanceIDs:)``.
    @discardableResult
    func deletePage(_ op: EditOperation.DeletePage) throws -> [DetachResult] {
        try validateDeletePage(op)
        let doomed = rootIDs(onPage: op.pageID).flatMap(descendantIDs(of:))
        return try layingOutAFirstPageChange {
            try invalidatingCaches(touching: doomed) {
                let plans = try detachPlans(deletingPage: op)
                let fills = fillDetaches(deletingPage: op, besides: plans)
                let detached = try detachingBeforeRemoval(plans: plans, fills: fills)
                invalidatingLayout(structurallyTouching: doomed) {
                    for id in doomed {
                        componentRegistry[id] = nil
                        nodes[id] = nil
                        children[id] = nil
                        parents[id] = nil
                        rootPages[id] = nil
                    }
                    pages.removeAll { $0.id == op.pageID }
                }
                _revisionCache?.forgetPage(op.pageID)
                return detached
            }
        }
    }
}

extension EditableDocument {
    /// The detaches a page delete makes first: one per instance it would strand.
    ///
    /// - Parameters:
    ///   - op: The delete.
    ///   - theme: Theme axes pinned over the default; see ``detachPlans(for:dropping:releasing:theme:cache:)``.
    /// - Returns: The plans.
    /// - Throws: ``EditingError/componentHasInstances(componentID:instanceIDs:)``.
    func detachPlans(deletingPage op: EditOperation.DeletePage, theme: [String: String] = [:]) throws -> [PlannedDetach] {
        let doomed = rootIDs(onPage: op.pageID).flatMap(descendantIDs(of:))
        let stranded = try instancesToDetach(removing: Set(doomed), target: nil, op.instances)
        return try detachPlans(stranding: stranded, removing: doomed, theme: theme)
    }

    /// The slot-fill detaches a page delete makes.
    ///
    /// - Parameters:
    ///   - op: The delete.
    ///   - plans: Its stored detaches.
    /// - Returns: The overrides to write.
    func fillDetaches(deletingPage op: EditOperation.DeletePage, besides plans: [PlannedDetach]) -> [PlannedFillDetach] {
        guard op.instances == .detach else { return [] }
        return fillDetaches(removing: rootIDs(onPage: op.pageID).flatMap(descendantIDs(of:)), besides: plans)
    }

    // MARK: - Guards

    /// Refuses a page on an insert or a move that names a parent, or a page the document
    /// does not hold.
    func validateTargetPage(_ pageID: String?, parentID: String?) throws {
        guard let pageID else { return }
        if let parentID {
            throw EditingError.pageWithParent(pageID: pageID, parentID: parentID)
        }
        try requirePage(pageID)
    }

    /// Checks a page insert.
    ///
    /// A replay toward a settled state (``WritePolicy/settled``) puts back or takes in a
    /// page under any id a file holds, a slash included; an authored page needs an id an
    /// address can spell (``PenID/isValid(_:)``).
    ///
    /// - Throws: ``EditingError/invalidNodeID(id:)``,
    ///   ``EditingError/reservedPageExtras(pageID:key:)``,
    ///   ``EditingError/duplicateNodeID(id:)``,
    ///   ``EditingError/invalidIndex(index:count:)`` or
    ///   ``EditingError/wouldCloseComponentLoop(path:)``.
    func validateInsertPage(_ op: EditOperation.InsertPage) throws {
        let id = op.page.id
        guard PenID.isValid(id) || _writePolicy == .settled, id != CRDTDocument.rootListID else {
            throw EditingError.invalidNodeID(id: id)
        }
        try refuseReservedExtras(op.page.extras, ofPage: id)
        // The kept page shows although it is deleted, so its deleter's undo takes its id.
        let kept = isKeptPage(id)
        guard kept || !isIDInUse(id) else { throw EditingError.duplicateNodeID(id: id) }
        var seen: Set<String> = [id]
        var pending = op.page.children
        while let node = pending.popLast() {
            guard !isIDInUse(node.id), seen.insert(node.id).inserted else {
                throw EditingError.duplicateNodeID(id: node.id)
            }
            pending += node.kind.inlineChildren
        }
        // Over the kept page, whose place the insert takes, any recorded index is clamped.
        if !kept {
            try validateIndex(op.index, count: pages.count)
        }
        for child in op.page.children {
            try refuseReusablePenDrops(in: child)
            try refuseVariantWrites(in: child, under: nil)
        }
        try refuseComponentLoops(closedBy: .insertPage(op))
    }

    /// Checks a page delete: the page exists, is not the only one, and strands nothing
    /// the operation may not detach.
    func validateDeletePage(_ op: EditOperation.DeletePage) throws {
        try requirePage(op.pageID)
        guard pages.count > 1 else { throw EditingError.lastPage(id: op.pageID) }
        _ = try instancesToDetach(
            removing: Set(rootIDs(onPage: op.pageID).flatMap(descendantIDs(of:))), target: nil, op.instances
        )
    }

    /// Checks a page move.
    func validateMovePage(_ op: EditOperation.MovePage) throws {
        try requirePage(op.pageID)
        try validateIndex(op.index, count: pages.count - 1)
    }

    /// Checks a page header update.
    func validateUpdatePage(_ op: EditOperation.UpdatePage) throws {
        try requirePage(op.pageID)
        try refuseReservedExtras(op.extras, ofPage: op.pageID)
    }

    /// Refuses extras that would be written over a page's own keys, which every peer
    /// refuses too.
    private func refuseReservedExtras(_ extras: PenExtras, ofPage pageID: String) throws {
        if let key = PenPage.ownKey(in: extras) {
            throw EditingError.reservedPageExtras(pageID: pageID, key: key)
        }
    }

    /// Refuses an id that names no page.
    func requirePage(_ pageID: String) throws {
        guard pageIndex(of: pageID) != nil else { throw EditingError.pageNotFound(id: pageID) }
    }

    /// Whether an id is the page a collaborative document shows only because it would
    /// otherwise show none (``CRDTDocument/isKeptPage(_:)``): one its deleter may put
    /// back under its own id.
    ///
    /// - Parameter pageID: The id.
    /// - Returns: `false` outside collaborative mode.
    func isKeptPage(_ pageID: String) -> Bool {
        pageIndex(of: pageID) != nil && crdtDocument?.isKeptPage(pageID) == true
    }

    // MARK: - Appliers

    func applyInsertPage(_ op: EditOperation.InsertPage) throws {
        let kept = isKeptPage(op.page.id) ? page(id: op.page.id) : nil
        try validateInsertPage(op)
        insertValidatedPage(op, replacing: kept)
    }

    /// The insert itself.
    ///
    /// - Parameters:
    ///   - op: An insert ``validateInsertPage(_:)`` has passed.
    ///   - kept: The kept page it replaces, whose boards stay on it, or `nil`.
    func insertValidatedPage(_ op: EditOperation.InsertPage, replacing kept: EditablePage?) {
        let inserted = op.page.children.flatMap(collectInsertedIDs(in:))
        layingOutAFirstPageChange {
            invalidatingLayout(structurallyTouching: inserted) {
                let page = EditablePage(
                    id: op.page.id, name: op.page.name, extras: op.page.extras,
                    rootIDs: op.page.children.map(\.id) + (kept?.rootIDs ?? [])
                )
                if kept != nil {
                    pages.removeAll { $0.id == page.id }
                }
                pages.insert(page, at: min(op.index ?? pages.count, pages.count))
                for root in kept?.rootIDs ?? [] {
                    rootPages[root] = page.id
                }
                for root in op.page.children {
                    rootPages[root.id] = page.id
                    flattenSubtree(root, parentID: nil)
                }
                for id in inserted {
                    updateComponentRegistry(for: id)
                }
            }
        }
        _revisionCache?.forgetPage(op.page.id)
    }

    func applyMovePage(_ op: EditOperation.MovePage) throws {
        try validateMovePage(op)
        guard let from = pageIndex(of: op.pageID), from != op.index else { return }
        layingOutAFirstPageChange {
            var reordered = pages
            reordered.insert(reordered.remove(at: from), at: op.index)
            pages = reordered
        }
    }

    func applyUpdatePage(_ op: EditOperation.UpdatePage) throws {
        try validateUpdatePage(op)
        guard let index = pageIndex(of: op.pageID) else { return }
        pages[index].name = op.name
        pages[index].extras = op.extras
        _revisionCache?.forgetPage(op.pageID)
    }

    /// Runs a page operation, asking for a full layout pass when it leaves another page
    /// first. The layout holds every page, but a host that draws the first page — one
    /// with no page switcher — has no node marked to tell it the page changed under it.
    private func layingOutAFirstPageChange<T>(_ body: () throws -> T) rethrows -> T {
        let before = firstPageID
        defer {
            if firstPageID != before {
                _layoutCache?.invalidateAll()
            }
        }
        return try body()
    }

    // MARK: - Inverses

    /// One page as a ``PenPage``, its nodes materialized.
    ///
    /// - Parameter pageID: The page.
    /// - Returns: The page.
    /// - Throws: ``EditingError/pageNotFound(id:)``.
    func materializePage(_ pageID: String) throws -> PenPage {
        guard let page = page(id: pageID) else { throw EditingError.pageNotFound(id: pageID) }
        var result = page.header
        result.children = try page.rootIDs.map { try materializeSubtree(rootID: $0) }
        return result
    }

    /// Inverse of a page insert. Replayed as the redo of a delete, it refuses only for
    /// instances the document draws, as an insert's inverse does.
    func prepareInverseInsertPage(_ op: EditOperation.InsertPage) -> EditOperation {
        .deletePage(EditOperation.DeletePage(pageID: op.page.id, instances: .refuseDrawn))
    }

    /// Inverse of a page delete: the whole page back at its position, then each detach
    /// taken back.
    func prepareInverseDeletePage(_ op: EditOperation.DeletePage) throws -> [EditOperation] {
        let restore: EditOperation = try .insertPage(EditOperation.InsertPage(
            page: materializePage(op.pageID), index: pageIndex(of: op.pageID)
        ))
        guard op.instances == .detach else { return [restore] }
        let plans = try detachPlans(deletingPage: op)
        return try [restore] + detachInverses(of: plans, fills: fillDetaches(deletingPage: op, besides: plans))
    }

    /// Inverse of a page move.
    func prepareInverseMovePage(_ op: EditOperation.MovePage) throws -> EditOperation {
        guard let index = pageIndex(of: op.pageID) else { throw EditingError.pageNotFound(id: op.pageID) }
        return .movePage(EditOperation.MovePage(pageID: op.pageID, index: index))
    }

    /// Inverse of a header update: the header as it stands.
    func prepareInverseUpdatePage(_ op: EditOperation.UpdatePage) throws -> EditOperation {
        guard let page = page(id: op.pageID) else { throw EditingError.pageNotFound(id: op.pageID) }
        return .updatePage(EditOperation.UpdatePage(pageID: page.id, name: page.name, extras: page.extras))
    }
}
