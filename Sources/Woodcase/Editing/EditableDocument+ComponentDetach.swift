//
//  EditableDocument+ComponentDetach.swift
//  Woodcase
//

import Foundation

/// Detaching a reusable `ref` — a component that is an alias — without taking the
/// component away.
///
/// The ref keeps its id and stays reusable, so its instances go on placing it; what its
/// chain cloned becomes its own, under new ids, and every `descendants` key and
/// connector end that reached those nodes through it moves to the copy. Pen does the
/// same when it deletes the component an alias names (pen CLI 0.3.22, headless,
/// `Delete`, 2026-12-02). The detach is carried out as ordinary edits, so a peer, an
/// inverse and the undo ledger read it as any other.
extension EditableDocument {
    /// One `ref` whose payload a rekey rewrites.
    struct RekeyedRef: Friendly {
        /// The stored `ref`.
        var refID: String
        /// Its kind as it stands.
        var before: PenNode.Kind
        /// Its kind with its keys moved.
        var after: PenNode.Kind
    }

    /// Whether detaching a ref leaves it a component: it is reusable and its chain
    /// resolves to something to copy.
    func keepsComponent(_ refID: String, expandingTo expanded: PenNode) throws -> Bool {
        let node = try requireNode(refID)
        guard node.isComponentDefinition, componentRegistry[refID] != nil else { return false }
        if case .ref = expanded.kind, expanded.id == refID {
            return false
        }
        return true
    }

    /// The copy a component-keeping detach writes over the ref: reusable, and with the
    /// ref's own unmodeled keys beside the copied root's.
    func keepingComponent(_ subtree: PenNode, of refID: String) throws -> PenNode {
        var result = subtree
        result.common.reusable = true
        for (key, value) in try requireNode(refID).extras.values {
            result.extras.values[key] = value
        }
        return result
    }

    /// The `ref`s that place a component, as the document and some pending copies hold
    /// them.
    func rekeyScope(of componentID: String, including subtrees: [PenNode] = []) -> ComponentRekeyScope {
        var names: Set = [componentID]
        for (id, node) in componentRegistry {
            guard case let .ref(data) = nodes[id]?.kind ?? node.kind,
                  componentPlacement(of: data, onChain: [])?.chain.contains(componentID) == true
            else { continue }
            names.insert(id)
        }
        var instances: Set<String> = []
        for (id, node) in nodes {
            guard case let .ref(data) = node.kind else { continue }
            if names.contains(data.ref) {
                instances.insert(id)
            }
            for entry in (data.descendants ?? [:]).values {
                Self.collectRefs(naming: names, in: .dictionary(entry.properties), into: &instances)
            }
            for value in (data.rootOverrides ?? [:]).values {
                Self.collectRefs(naming: names, in: value, into: &instances)
            }
        }
        var pending = subtrees
        while let node = pending.popLast() {
            if case let .ref(data) = node.kind, names.contains(data.ref) {
                instances.insert(node.id)
            }
            pending.append(contentsOf: node.kind.inlineChildren)
        }
        return ComponentRekeyScope(names: names, instances: instances)
    }

    /// The rekey and scope of each component-keeping detach of a run, for the connector
    /// ends that step into instances of one.
    func connectorRekeys(of plans: [PlannedDetach]) -> [(ComponentRekey, ComponentRekeyScope)] {
        let subtrees = plans.map(\.subtree)
        return plans.compactMap { plan in
            guard case let .component(rekey) = plan.form else { return nil }
            return (rekey, rekeyScope(of: rekey.componentID, including: subtrees))
        }
    }

    /// The copies of a run of detaches, with the keys their instances hold moved by every
    /// component-keeping detach of the run, whichever of them runs first.
    func rekeyingSubtrees(of plans: [PlannedDetach]) -> [PlannedDetach] {
        var result = plans
        for (index, plan) in plans.enumerated() {
            guard let outside = plan.outsideRekey, plans.count > 1 else { continue }
            let rekey = rekeying(by: [outside])
            for other in result.indices where other != index {
                guard let written = try? SlotJSON.json(of: result[other].subtree) else { continue }
                let moved = rekey(written)
                guard moved != written, let decoded = SlotJSON.node(from: moved) else { continue }
                result[other].subtree = decoded
            }
        }
        for (index, plan) in plans.enumerated() {
            guard case let .component(rekey) = plan.form else { continue }
            let scope = rekeyScope(of: rekey.componentID, including: plans.map(\.subtree))
            for other in result.indices where other != index {
                let subtree = result[other].subtree
                guard let written = try? SlotJSON.json(of: subtree) else { continue }
                let moved = rekeying(written, by: rekey, scope: scope)
                guard moved != written, let decoded = SlotJSON.node(from: moved) else { continue }
                result[other].subtree = decoded
            }
        }
        return result
    }

    /// The stored `ref`s a rekey changes, in document order.
    ///
    /// - Parameters:
    ///   - rekey: The rekey.
    ///   - skipped: Refs a detach replaces, whose payloads are not rewritten.
    /// - Returns: Each ref's kind before and after.
    func rekeyedRefs(by rekey: ComponentRekey, besides skipped: Set<String>) -> [RekeyedRef] {
        let scope = rekeyScope(of: rekey.componentID)
        return nodeIDsInDocumentOrder().compactMap { id in
            guard !skipped.contains(id), let node = nodes[id], case var .ref(data) = node.kind else { return nil }
            var descendants: [String: PenDescendantOverride] = [:]
            for (key, override) in (data.descendants ?? [:]).sorted(by: { $0.key < $1.key }) {
                // An entry under a spelling Pen drops stays as written.
                guard appliesOverrideKey(key, ofInstance: id),
                      case let .dictionary(properties) = rekeying(.dictionary(override.properties), by: rekey, scope: scope)
                else {
                    descendants[key] = override
                    continue
                }
                let moved = rekey.renaming(key, inside: scope.names.contains(data.ref), instances: scope.instances)
                descendants[moved] = PenDescendantOverride(properties: properties)
            }
            if data.descendants != nil {
                data.descendants = descendants
            }
            data.rootOverrides = data.rootOverrides?.mapValues { rekeying($0, by: rekey, scope: scope) }
            let after = PenNode.Kind.ref(data)
            guard after != node.kind else { return nil }
            return RekeyedRef(refID: id, before: node.kind, after: after)
        }
    }

    /// The edits a component-keeping detach is made of, connector rewrites left out.
    ///
    /// Read from the document as it stands, so the `ref`s earlier edits of the same
    /// change wrote are rekeyed with the rest.
    func componentDetachSteps(of plan: PlannedDetach, rekey: ComponentRekey) throws -> [EditOperation] {
        let node = try requireNode(plan.refID)
        let copy = plan.subtree
        let empty: EditOperation.UpdateKind.EmptyChildren? = copy.kind.canHaveChildren
            ? (copy.kind.declaredChildIDs == nil ? .absent : .declared)
            : nil
        var steps: [EditOperation] = [
            .updateKind(.init(nodeID: plan.refID, kind: copy.kind.withEmptyChildren(), emptyChildren: empty)),
            .updateCommon(.init(nodeID: plan.refID, common: copy.common)),
        ]
        let added = Self.extrasAdded(to: node, by: copy)
        if !added.isEmpty {
            steps.append(.setProperties(.init(nodeID: plan.refID, properties: added)))
        }
        steps += copy.kind.inlineChildren.enumerated().map { index, child in
            .insertNode(.init(node: child, parentID: plan.refID, index: index, pageID: nil))
        }
        // Moved together with the keys that reach a ref inside another component, where
        // this one is.
        let moved = plan.outsideRekey == nil
            ? rekeyedRefs(by: rekey, besides: [plan.refID])
            : refsRekeyedFromOutside(by: [plan])
        return steps + moved.map { ref in
            .updateKind(.init(nodeID: ref.refID, kind: ref.after))
        }
    }

    /// The edits that take a component-keeping detach back, prepared before it runs.
    ///
    /// - Parameters:
    ///   - plan: The detach.
    ///   - rekey: Its rekey.
    ///   - plans: The other detaches of the same run, whose refs their own inverses put
    ///     back.
    /// - Returns: The copy removed, the ref as it was, and each rekeyed ref's payload.
    func componentDetachInverse(
        of plan: PlannedDetach, rekey: ComponentRekey, besides plans: [PlannedDetach]
    ) throws -> [EditOperation] {
        let node = try requireNode(plan.refID)
        var steps: [EditOperation] = plan.subtree.kind.inlineChildren.reversed().map { child in
            .deleteNode(.init(nodeID: child.id))
        }
        let added = Self.extrasAdded(to: node, by: plan.subtree)
        if !added.isEmpty {
            steps.append(.setProperties(.init(nodeID: plan.refID, properties: added.mapValues { _ in .null })))
        }
        steps += [
            .updateKind(.init(nodeID: plan.refID, kind: node.kind)),
            .updateCommon(.init(nodeID: plan.refID, common: node.common)),
        ]
        let skipped = Set(plans.map(\.refID) + [plan.refID])
        return steps + rekeyedRefs(by: rekey, besides: skipped).map { ref in
            .updateKind(.init(nodeID: ref.refID, kind: ref.before))
        }
    }

    /// The unmodeled keys a copy's root has that the ref lacks, by property path.
    private static func extrasAdded(to node: PenNode, by copy: PenNode) -> [String: AnyCodable] {
        var result: [String: AnyCodable] = [:]
        for (key, value) in copy.extras.values where node.extras.values[key] == nil {
            result[NodePropertyCodec.extrasPrefix + key] = value
        }
        return result
    }

    /// A raw .pen value with the keys of every `ref` written inside it moved.
    private func rekeying(_ value: AnyCodable, by rekey: ComponentRekey, scope: ComponentRekeyScope) -> AnyCodable {
        switch value {
        case let .array(items):
            return .array(items.map { rekeying($0, by: rekey, scope: scope) })
        case let .dictionary(object):
            var result = object.mapValues { rekeying($0, by: rekey, scope: scope) }
            guard SlotJSON.isRef(object),
                  case let .string(name)? = object[PenNodePatcher.refKey],
                  case let .dictionary(descendants)? = object[SlotJSON.descendantsKey]
            else { return .dictionary(result) }
            let map = descendants.compactMapValues { entry -> [String: AnyCodable]? in
                if case let .dictionary(properties) = entry {
                    properties
                } else {
                    nil
                }
            }
            var moved: [String: AnyCodable] = [:]
            for (key, entry) in descendants.sorted(by: { $0.key < $1.key }) {
                guard appliesFillKey(key, among: map, onInstanceOf: name) else {
                    moved[key] = entry
                    continue
                }
                let renamed = rekey.renaming(key, inside: scope.names.contains(name), instances: scope.instances)
                moved[renamed] = rekeying(entry, by: rekey, scope: scope)
            }
            result[SlotJSON.descendantsKey] = .dictionary(moved)
            return .dictionary(result)
        default:
            return value
        }
    }

    /// Records the ids of the `ref`s inside a raw .pen value that name one of some
    /// components.
    private static func collectRefs(naming names: Set<String>, in value: AnyCodable, into found: inout Set<String>) {
        var pending = [value]
        while let next = pending.popLast() {
            switch next {
            case let .array(items):
                pending.append(contentsOf: items)
            case let .dictionary(object):
                if SlotJSON.isRef(object),
                   case let .string(name)? = object[PenNodePatcher.refKey], names.contains(name),
                   case let .string(id)? = object[SlotJSON.idKey]
                {
                    found.insert(id)
                }
                pending.append(contentsOf: object.values)
            default:
                continue
            }
        }
    }
}
