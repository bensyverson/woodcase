//
//  EditableDocument+DetachConnectors.swift
//  Woodcase
//

import Foundation

/// The connector ends a detach rewrites.
///
/// A detach gives every node of the instance a derived id
/// (``SubtreeIDPlan/detaching(_:refID:replica:avoiding:)``), the root included, so a
/// connector end naming the instance (`Card`), a node drawn inside it (`Card/title`), a
/// node of one of its slot fills, or a node inside an instance nested in it would name
/// nothing afterward. The detach rewrites each such end to the detached copy's id — for a
/// node inside a nested instance, which the detach leaves an instance, the path through
/// that instance's copy (`ok/badge/pip` becomes `<badge copy>/pip`) — in the same edit: the flat store writes the rewrite with the expansion, a collaborative detach
/// replicates it with the delete and insert it decomposes into, and the detach's inverse
/// puts the ends back. Keeping the root's own id instead would split the collaborative
/// detach, whose delete tombstones the ref's id (integrator's ruling, session 48).
///
/// A delete that detaches an instance written inside a slot fill, or as a replacement
/// entry, in place (``fillDetaches(deleting:besides:)``) renames its nodes the same way,
/// under the ref that writes the fill (`Card1/Btn2/Label` becomes `Card1/<label copy>`),
/// so its ends are rewritten by the same rule, after the overrides run.
extension EditableDocument {
    /// One connector a run of detaches rewrites.
    struct DetachedConnector {
        /// The connector.
        var connectorID: String
        /// Its kind before the run.
        var before: PenNode.Kind
        /// Its kind after the run, its ends renamed.
        var after: PenNode.Kind
    }

    /// The connectors a run of detaches rewrites, in document order, read from the
    /// document as it stands.
    ///
    /// Each end is passed through every fill detach and then every plan in turn — the
    /// order a detaching delete runs them in — so a connector with one end in each of
    /// two instances detached together comes out with both ends rewritten.
    ///
    /// - Parameters:
    ///   - plans: The stored detaches, in the order they run.
    ///   - fills: The detaches in place of instances that overrides write, which run
    ///     before `plans` (``fillDetaches(deleting:besides:)``).
    /// - Returns: The connectors whose ends change, before and after.
    func detachedConnectors(for plans: [PlannedDetach], fills: [PlannedFillDetach] = []) -> [DetachedConnector] {
        let renames = fills.map { ($0.override.refNodeID, $0.endMapping) } + plans.map { ($0.refID, $0.endMapping) }
        guard !renames.isEmpty else { return [] }
        let rekeys = connectorRekeys(of: plans)
        var rewritten: [String: DetachedConnector] = [:]
        for (id, node) in nodes {
            guard case var .connection(data) = node.kind else { continue }
            for (refID, mapping) in renames {
                data.source.path = Self.detachedPath(data.source.path, from: refID, by: mapping)
                data.target.path = Self.detachedPath(data.target.path, from: refID, by: mapping)
            }
            for (rekey, scope) in rekeys {
                data.source.path = rekey.renaming(data.source.path, inside: false, instances: scope.instances)
                data.target.path = rekey.renaming(data.target.path, inside: false, instances: scope.instances)
            }
            let after = PenNode.Kind.connection(data)
            guard after != node.kind else { continue }
            rewritten[id] = DetachedConnector(connectorID: id, before: node.kind, after: after)
        }
        guard !rewritten.isEmpty else { return [] }
        return nodeIDsInDocumentOrder().compactMap { rewritten[$0] }
    }

    /// The edits that rewrite the connector ends one detach leaves naming its instance.
    ///
    /// - Parameter plan: The detach, from ``detachPlans(for:)``.
    /// - Returns: One ``EditOperation/updateKind(_:)`` per connector it rewrites.
    func connectorRewrites(for plan: PlannedDetach) -> [EditOperation] {
        detachedConnectors(for: [plan]).map { connector in
            .updateKind(EditOperation.UpdateKind(nodeID: connector.connectorID, kind: connector.after))
        }
    }

    /// Everything one detach rewrites elsewhere: the connector ends, and for a ref inside
    /// a component the keys instances reach it by. A detach that keeps its component
    /// writes those keys among its own steps.
    func referenceRewrites(for plan: PlannedDetach) -> [EditOperation] {
        if case .component = plan.form {
            return connectorRewrites(for: plan)
        }
        return connectorRewrites(for: plan) + keyRewrites(for: [plan])
    }

    /// The edits that rewrite the connector ends a run of fill detaches leaves naming
    /// the instances they detach, to run once their overrides have.
    ///
    /// - Parameter fills: The fill detaches, from ``fillDetaches(deleting:besides:)``.
    /// - Returns: One ``EditOperation/updateKind(_:)`` per connector they rewrite.
    func connectorRewrites(for fills: [PlannedFillDetach]) -> [EditOperation] {
        guard !fills.isEmpty else { return [] }
        return detachedConnectors(for: [], fills: fills).map { connector in
            .updateKind(EditOperation.UpdateKind(nodeID: connector.connectorID, kind: connector.after))
        }
    }

    /// The edits that put back the connector ends a run of detaches rewrites, and the keys
    /// it moves on other instances, for its inverse.
    ///
    /// - Parameters:
    ///   - plans: The stored detaches, in the order they run.
    ///   - fills: The fill detaches that run before them.
    /// - Returns: One ``EditOperation/updateKind(_:)`` per connector and rekeyed `ref`,
    ///   restoring its kind.
    func connectorRestores(for plans: [PlannedDetach], fills: [PlannedFillDetach] = []) -> [EditOperation] {
        detachedConnectors(for: plans, fills: fills).map { connector in
            .updateKind(EditOperation.UpdateKind(nodeID: connector.connectorID, kind: connector.before))
        } + keyRestores(for: plans, fills: fills)
    }

    /// The connectors among some a delete would take that detaching some instances first
    /// keeps instead.
    ///
    /// A delete takes a connector with an end naming a removed node, a component's own
    /// node an instance shows among them (`Label` in `Chip/Label`). Detaching the
    /// instance first rewrites that end to the detached copy, which the delete leaves be,
    /// so the connector stays — unless an end still names a removed node after the
    /// rewrite. An instance of a removed component nested in a detached one is detached
    /// by the delete too, so an end through it is judged by where that leaves it.
    ///
    /// - Parameters:
    ///   - connectorIDs: The connectors the delete, planned before the detaches, takes.
    ///   - refIDs: The instances detached first, in order.
    ///   - fills: The fill detaches that run before them.
    ///   - removed: Every node the delete removes, descendants included.
    ///   - theme: Theme axes pinned over the default, which the detaches are placed under.
    /// - Returns: The connectors the delete should leave.
    func connectorsKept(
        _ connectorIDs: [String],
        detaching refIDs: [String],
        fills: [PlannedFillDetach] = [],
        removing removed: Set<String>,
        theme: [String: String] = [:]
    ) throws -> Set<String> {
        guard !refIDs.isEmpty || !fills.isEmpty, !connectorIDs.isEmpty else { return [] }
        let candidates = Set(connectorIDs)
        var kept: Set<String> = []
        let doomed = removed.filter { componentRegistry[$0] != nil }
        let connectors = try detachedConnectors(for: detachPlans(for: refIDs, dropping: doomed, releasing: removed, theme: theme), fills: fills)
        for connector in connectors where candidates.contains(connector.connectorID) {
            guard case let .connection(data) = connector.after else { continue }
            let touches = [data.source.path, data.target.path].contains { path in
                path.split(separator: NodeAddress.separator).contains { removed.contains(String($0)) }
            }
            if !touches {
                kept.insert(connector.connectorID)
            }
        }
        return kept
    }

    /// What every connector end a detach renames names, mapped to its derived id: the
    /// plan's id mapping, and each instance's own path mapped to its root's.
    ///
    /// An expansion spells an instance's root `<instance path>/<component root>`
    /// (`Card/Button`, `Card/row/Item`), but a connector end names the instance by its
    /// path alone (`Card`, `Card/row`). A node is an instance root when the path before
    /// its last step differs from its parent's — the step into a new instance — and the
    /// expansion's own root always is one, its path the ref's id.
    ///
    /// - Parameters:
    ///   - expanded: The expansion, before its ids are replaced.
    ///   - refID: The ref being detached.
    ///   - idMapping: Expanded id → derived id, for every node of `expanded`.
    /// - Returns: `idMapping`, with each instance path added.
    static func endMapping(of expanded: PenNode, refID: String, idMapping: [String: String]) -> [String: String] {
        var mapping = idMapping
        mapping[refID] = idMapping[expanded.id]
        var pending: [(node: PenNode, parentPath: String?)] = expanded.kind.inlineChildren.map { ($0, instancePath(of: expanded.id)) }
        while let (node, parentPath) = pending.popLast() {
            let path = instancePath(of: node.id)
            if let path, path != parentPath, mapping[path] == nil {
                mapping[path] = idMapping[node.id]
            }
            pending.append(contentsOf: node.kind.inlineChildren.map { ($0, path) })
        }
        return mapping
    }

    /// An expanded id without its last step, or `nil` for an id with one step.
    private static func instancePath(of expandedID: String) -> String? {
        expandedID.lastIndex(of: NodeAddress.separator).map { String(expandedID[..<$0]) }
    }

    /// A connector end's path after a detach.
    ///
    /// A path names a stored node by id and steps into instances (`instance/child`). The
    /// steps from the detached ref on are the ref's expanded id spelling, which the
    /// detach's end mapping renames — the longest prefix it knows, so a node inside
    /// an instance nested in the detached one keeps the steps past that instance. Steps
    /// before the ref are kept: they reach it through instances of a component holding it.
    ///
    /// A fill detach's mapping is spelled the same way from the ref that writes the
    /// fill, so the one rule serves both.
    ///
    /// - Parameters:
    ///   - path: The end's path.
    ///   - refID: The detached ref, or the ref whose fill a fill detach rewrites.
    ///   - mapping: The detach's end mapping.
    /// - Returns: The path naming the same node after the detach, or `path` unchanged
    ///   when it does not pass through the ref.
    static func detachedPath(_ path: String, from refID: String, by mapping: [String: String]) -> String {
        let steps = path.split(separator: NodeAddress.separator, omittingEmptySubsequences: false).map(String.init)
        guard let start = steps.firstIndex(of: refID) else { return path }
        let separator = String(NodeAddress.separator)
        let renamed = StructuralEditPlan(operations: [], renamedIDs: mapping)
            .renamed(steps[start...].joined(separator: separator))
        return (steps[..<start] + [renamed]).joined(separator: separator)
    }
}
