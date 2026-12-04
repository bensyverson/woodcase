//
//  ChangeKey+Operation.swift
//  Woodcase
//

import Foundation

public extension ChangeKey {
    /// The keys an operation writes, computed against the document *before* it is applied.
    ///
    /// Call this where you would call ``EditableDocument/prepareInverse(of:)``: a delete's
    /// keys name every node the subtree holds, which only the document before the delete
    /// knows. Every case of ``EditOperation`` is mapped here, without a `default`, so a
    /// new case cannot ship unkeyed.
    ///
    /// - A whole-struct ``EditOperation/updateCommon(_:)`` or same-case
    ///   ``EditOperation/updateKind(_:)`` writes only the paths that differ, exactly as
    ///   ``EditOperation/normalized(in:)`` rewrites it.
    /// - A change of node type writes ``wholeKindPath`` *and* every `kind.*` path of
    ///   both kinds, so a later write to any one of them meets it.
    /// - A ``EditOperation/detachRef(_:)``, and a delete that detaches instances, write
    ///   the existence of each ref removed and of every node its expansion inserts — the
    ///   ids come from the same detach plan the operation carries out — and the ends of
    ///   every connector the detach rewrites.
    /// - ``EditOperation/setDocumentProperties(_:)`` writes ``document(_:)`` per key.
    /// - A write of `common.metadata` writes one key per metadata entry it changes
    ///   (`common.metadata.woodcase.tint`), the keys a collaborator's replicated entry
    ///   write stamps (<doc:PenMetadataNamespace>).
    ///
    /// - Parameters:
    ///   - operation: The operation about to be applied.
    ///   - document: The document it will be applied to, as it stands.
    /// - Returns: The keys, without duplicates, in a stable order.
    /// - Throws: ``EditingError/nodeNotFound(id:)`` when an operation that needs the
    ///   document's view of a node names one the document does not hold.
    static func keys(of operation: EditOperation, in document: EditableDocument) throws -> [ChangeKey] {
        let keys: [ChangeKey] = switch operation {
        case let .insertNode(op):
            document.collectInsertedIDs(in: op.node).map { .existence(node: $0) } + [.placement(node: op.node.id)]
        case let .deleteNode(op):
            try deleteKeys(op, in: document)
        case let .moveNode(op):
            try [.placement(node: document.requireNode(op.nodeID).id)]
        case let .replaceSubtree(op):
            try replaceKeys(op, in: document)
        case let .updateCommon(op):
            try storedCommonKeys(op, in: document)
        case let .updateKind(op):
            try kindWriteKeys(op, in: document)
        case let .setProperties(op):
            propertyKeys(op, in: document)
        case let .overrideDescendant(op):
            Set(op.properties.keys).union(op.unset).sorted().map {
                .override(ref: op.refNodeID, descendant: op.descendantID, key: $0)
            }
        case let .overrideRoot(op):
            Set(op.properties.keys).union(op.unset).sorted().map { .rootOverride(ref: op.refNodeID, key: $0) }
        case let .detachRef(op):
            try detachKeys(document.detachPlans(for: [op.refNodeID], theme: op.theme ?? [:]), in: document)
        case let .addVariable(op):
            [.variable(name: op.name)]
        case let .updateVariable(op):
            [.variable(name: op.name)]
        case let .removeVariable(op):
            [.variable(name: op.name)]
        case let .addImport(op):
            [.importAlias(op.alias)]
        case let .updateImport(op):
            [.importAlias(op.alias)]
        case let .removeImport(op):
            [.importAlias(op.alias)]
        case let .addThemeAxis(op):
            [.themeAxis(op.name)]
        case let .updateThemeAxis(op):
            [.themeAxis(op.name)]
        case let .removeThemeAxis(op):
            [.themeAxis(op.name)]
        case let .setDocumentProperties(op):
            op.properties.keys.sorted().map { .document($0) }
        case let .insertPage(op):
            [.page(id: op.page.id, field: .existence)]
                + op.page.children.flatMap(document.collectInsertedIDs(in:)).map { .existence(node: $0) }
                + op.page.children.map { .placement(node: $0.id) }
        case let .deletePage(op):
            try deletePageKeys(op, in: document)
        case let .movePage(op):
            [.page(id: op.pageID, field: .order)]
        case let .updatePage(op):
            updatePageKeys(op, in: document)
        }
        return unique(keys)
    }

    /// The paths a property write to one node changes, as keys.
    ///
    /// - Parameters:
    ///   - nodeID: The node written.
    ///   - old: Its kind as it stands.
    ///   - new: The kind written.
    /// - Returns: The changed `kind.*` paths, or for a change of node type
    ///   ``wholeKindPath`` followed by every path of both kinds.
    internal static func kindKeys(nodeID: String, old: PenNode.Kind, new: PenNode.Kind) -> [ChangeKey] {
        let changed = PropertyDiff.diffKind(old: old, new: new)
        guard changed.contains(kindTypePath) else {
            return changed.sorted().map { .property(node: nodeID, path: $0) }
        }
        let paths = changed.subtracting([kindTypePath])
            .union(PropertyDiff.allKindKeys(old))
            .union(PropertyDiff.allKindKeys(new))
        return [.property(node: nodeID, path: wholeKindPath)]
            + paths.sorted().map { .property(node: nodeID, path: $0) }
    }

    /// The keys of a shared-property write, as the node stores what it writes.
    private static func storedCommonKeys(
        _ op: EditOperation.UpdateCommon, in document: EditableDocument
    ) throws -> [ChangeKey] {
        let node = try document.requireNode(op.nodeID)
        return commonKeys(nodeID: node.id, old: node.common, new: node.storing(common: op.common).common)
    }

    /// A kind write's keys: the kind paths it changes, and the metadata entries it writes
    /// where a dash among a ref's overrides moves there.
    private static func kindWriteKeys(_ op: EditOperation.UpdateKind, in document: EditableDocument) throws -> [ChangeKey] {
        let node = try document.requireNode(op.nodeID)
        return kindKeys(nodeID: node.id, old: node.kind, new: op.kind)
            + metadataKeys(nodeID: node.id, from: node.common.metadata, to: node.storing(kind: op.kind).common.metadata)
    }

    /// A delete's keys: every node of the subtree, its root's place, each instance a
    /// detaching delete will detach, and each slot fill it rewrites to detach one there.
    private static func deleteKeys(_ op: EditOperation.DeleteNode, in document: EditableDocument) throws -> [ChangeKey] {
        _ = try document.requireNode(op.nodeID)
        var keys: [ChangeKey] = document.descendantIDs(of: op.nodeID).map { .existence(node: $0) }
        keys.append(.placement(node: op.nodeID))
        if op.instances == .detach {
            let plans = try document.detachPlans(deleting: op)
            let fills = document.fillDetaches(deleting: op, besides: plans)
            keys += detachKeys(plans, fills: fills, in: document)
            for fill in fills {
                keys += try Self.keys(of: .overrideDescendant(fill.override), in: document)
            }
        }
        return keys
    }

    /// A page delete's keys: the page, every node on it and its boards' places, and what
    /// its detaches write.
    private static func deletePageKeys(_ op: EditOperation.DeletePage, in document: EditableDocument) throws -> [ChangeKey] {
        try document.requirePage(op.pageID)
        let roots = document.rootIDs(onPage: op.pageID)
        var keys: [ChangeKey] = [.page(id: op.pageID, field: .existence)]
        keys += roots.flatMap(document.descendantIDs(of:)).map { .existence(node: $0) }
        keys += roots.map { .placement(node: $0) }
        guard op.instances == .detach else { return keys }
        let plans = try document.detachPlans(deletingPage: op)
        let fills = document.fillDetaches(deletingPage: op, besides: plans)
        keys += detachKeys(plans, fills: fills, in: document)
        for fill in fills {
            keys += try Self.keys(of: .overrideDescendant(fill.override), in: document)
        }
        return keys
    }

    /// A header update's keys: the fields it changes.
    private static func updatePageKeys(_ op: EditOperation.UpdatePage, in document: EditableDocument) -> [ChangeKey] {
        let page = document.page(id: op.pageID)
        var keys: [ChangeKey] = []
        if page?.name != op.name {
            keys.append(.page(id: op.pageID, field: .name))
        }
        if page?.extras != op.extras {
            keys.append(.page(id: op.pageID, field: .extras))
        }
        return keys
    }

    /// A run of detaches' keys: each ref's existence and the existence of every node its
    /// planned expansion inserts, from the same plan the detach itself carries out, then
    /// the ends of every connector the run — and the fill detaches before it — rewrites.
    private static func detachKeys(
        _ plans: [EditableDocument.PlannedDetach],
        fills: [EditableDocument.PlannedFillDetach] = [],
        in document: EditableDocument
    ) -> [ChangeKey] {
        plans.flatMap { plan in
            [ChangeKey.existence(node: plan.refID)]
                + document.collectInsertedIDs(in: plan.subtree).map { .existence(node: $0) }
                + componentKeys(of: plan, among: plans, in: document)
        } + document.detachedConnectors(for: plans, fills: fills).flatMap { connector in
            kindKeys(nodeID: connector.connectorID, old: connector.before, new: connector.after)
        } + document.refsRekeyedFromOutside(by: plans, fills: fills).flatMap { ref in
            kindKeys(nodeID: ref.refID, old: ref.before, new: ref.after)
        }
    }

    /// What a detach that keeps a component writes besides the nodes it inserts: the
    /// ref's own data, and the `descendants` of the instances it rekeys.
    private static func componentKeys(
        of plan: EditableDocument.PlannedDetach,
        among plans: [EditableDocument.PlannedDetach],
        in document: EditableDocument
    ) -> [ChangeKey] {
        guard case let .component(rekey) = plan.form, let node = document.nodes[plan.refID] else { return [] }
        let own = commonKeys(nodeID: node.id, old: node.common, new: plan.subtree.common)
            + kindKeys(nodeID: node.id, old: node.kind, new: plan.subtree.kind.withEmptyChildren())
        return own + document.rekeyedRefs(by: rekey, besides: Set(plans.map(\.refID))).flatMap { ref in
            kindKeys(nodeID: ref.refID, old: ref.before, new: ref.after)
        }
    }

    /// A replace's keys: the root's changed properties and the existence of every
    /// descendant on either side, since all of them are swapped out.
    private static func replaceKeys(
        _ op: EditOperation.ReplaceSubtree,
        in document: EditableDocument
    ) throws -> [ChangeKey] {
        let root = try document.requireNode(op.node.id)
        var keys = commonKeys(nodeID: root.id, old: root.common, new: op.node.common)
        keys += kindKeys(nodeID: root.id, old: root.kind, new: op.node.kind.withEmptyChildren())
        keys += Set(root.extras.values.keys).union(op.node.extras.values.keys).sorted()
            .filter { root.extras[$0] != op.node.extras[$0] }
            .map { .property(node: root.id, path: "\(NodePropertyCodec.extrasPrefix)\($0)") }
        let old = document.descendantIDs(of: root.id).dropFirst()
        let new = document.collectInsertedIDs(in: op.node).dropFirst()
        keys += Set(old).union(new).sorted().map { .existence(node: $0) }
        return keys
    }

    /// The marker ``PropertyDiff/diffKind(old:new:)`` emits for a change of node type.
    internal static let kindTypePath = "kind.type"

    /// The keys in their first-seen order, each once.
    private static func unique(_ keys: [ChangeKey]) -> [ChangeKey] {
        var seen = Set<ChangeKey>()
        return keys.filter { seen.insert($0).inserted }
    }
}
