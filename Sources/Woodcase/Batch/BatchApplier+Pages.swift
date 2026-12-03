//
//  BatchApplier+Pages.swift
//  Woodcase
//

import Foundation

/// The batch grammar's page lines, each the public planner's page verb.
extension BatchApplier {
    /// A `pageAdd` line: ``EditPlanner/planAddPage(name:at:in:)``. Its `rev` guards the
    /// document.
    static func planPageAdd(_ op: BatchOperation.PageAddOp, in document: EditableDocument) throws -> BatchPlan {
        let plan = try EditPlanner.planAddPage(name: op.name, at: op.at, in: document)
        return BatchPlan(
            operations: plan.operations,
            expectedDocumentRevision: op.rev,
            createdRootID: plan.pageID,
            actedOnID: plan.pageID
        )
    }

    /// A `pageRename` line: ``EditPlanner/planRenamePage(_:name:in:)``.
    static func planPageRename(
        _ op: BatchOperation.PageRenameOp, in document: EditableDocument, tags: [String: String]
    ) throws -> BatchPlan {
        let id = try pageID(op.page, in: document, tags: tags)
        return try BatchPlan(
            operations: EditPlanner.planRenamePage(id, name: op.name, in: document),
            expecting: expecting(op.rev, on: id),
            actedOnID: id
        )
    }

    /// A `pageMv` line: ``EditPlanner/planMovePage(_:to:in:)``.
    static func planPageMove(
        _ op: BatchOperation.PageMoveOp, in document: EditableDocument, tags: [String: String]
    ) throws -> BatchPlan {
        let id = try pageID(op.page, in: document, tags: tags)
        return try BatchPlan(
            operations: EditPlanner.planMovePage(id, to: op.at, in: document),
            expecting: expecting(op.rev, on: id),
            actedOnID: id
        )
    }

    /// A `pageRm` line: ``EditPlanner/planDeletePage(_:components:in:layout:)``.
    static func planPageRemove(
        _ op: BatchOperation.PageRemoveOp, in document: EditableDocument, tags: [String: String]
    ) throws -> BatchPlan {
        let id = try pageID(op.page, in: document, tags: tags)
        let plan = try EditPlanner.planDeletePage(id, components: op.components, in: document) { layout(of: document) }
        return BatchPlan(
            operations: plan.operations,
            expecting: expecting(op.rev, on: id),
            actedOnID: id,
            divergences: divergences(of: plan, removing: id, in: document)
        )
    }

    /// What a planned delete of a page or a node did beyond the delete asked for.
    ///
    /// - Parameters:
    ///   - plan: The delete.
    ///   - id: The page or node the line named.
    ///   - document: The document before it.
    static func divergences(
        of plan: DeletionPlan, removing id: String, in document: EditableDocument
    ) -> [WriteDivergence] {
        var found = [
            componentMove(of: plan.movedComponentIDs, removing: id, in: document),
            detachment(of: plan.detachedInstanceIDs, removing: id, in: document),
            connectorRemoval(of: plan.connectorIDs, removing: id, in: document),
        ].compactMap(\.self)
        found += pageCrossing(placed: plan.placed, split: plan.splitConnectorIDs, in: document)
        return found
    }

    /// The layout of a document as it stands, for a plan that measures.
    static func layout(of document: EditableDocument) -> PenLayoutState {
        PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
    }

    /// The page a page line names: by name or id, or by the `@tag` of an earlier
    /// `pageAdd`.
    private static func pageID(
        _ address: NodeAddress, in document: EditableDocument, tags: [String: String]
    ) throws -> String {
        if case let .tag(name, path) = address, path.isEmpty, let id = tags[name], document.page(id: id) != nil {
            return id
        }
        return try document.resolvePage(address.description)
    }

    /// The note a delete that moved components out of its way writes.
    private static func componentMove(
        of ids: [String], removing target: String, in document: EditableDocument
    ) -> WriteDivergence? {
        guard !ids.isEmpty else { return nil }
        let name = displayName(of: target, in: document)
        let paths = ids.map { document.namePath(of: $0) }.joined(separator: ", ")
        let kept = ids.contains(target) ? ", so it was not deleted" : ""
        return WriteDivergence(
            kind: .movedComponents,
            severity: .note,
            target: name,
            requested: "removing \(name)",
            applied: "moving \(ids.count == 1 ? "1 component" : "\(ids.count) components") off it first",
            note: "removing \(name) moved the components still used elsewhere to the top level of another "
                + "page\(kept): \(paths)"
        )
    }

    /// What a note calls a node or a page: its name, or its id.
    static func displayName(of id: String, in document: EditableDocument) -> String {
        document.node(id: id)?.common.name ?? document.page(id: id)?.name ?? id
    }
}
