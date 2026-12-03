//
//  ComponentLoopRevert+Content.swift
//  Woodcase
//

import Foundation

/// A rewrite left out for a loop: only what makes the node close it goes back to what
/// the base gave, so the file's other changes to the node still merge.
///
/// A part is the external side's to withdraw when the merge holds the file's value of it
/// and the local side holds another. The parts, in the order they are looked for:
///
/// - the `reusable` flag, on an end of the edge the file made a component;
/// - a retype, when the new kind renders the target;
/// - a `ref` retargeted at the target, together with the overrides and variant written
///   for it, which name nodes and axes of the component they point at;
/// - single override keys, or a whole-node replacement, naming the target.
extension ComponentLoopRevert {
    /// The external document without the part of the node that closes the loop, and a
    /// conflict for each part taken out; `nil` when the file changed no such part.
    ///
    /// - Parameters:
    ///   - local: The node as the local side holds it.
    ///   - combined: The node as the merge holds it.
    ///   - external: The node as the external side holds it.
    func withdrawingContent(local: PenNode, combined: PenNode, external: PenNode) -> (EditableDocument, [MergeConflict])? {
        let origin = base.nodes[id] ?? local
        var node = external
        var conflicts: [MergeConflict] = []

        if id == edge.source || id == edge.target,
           combined.common.reusable == true, local.common.reusable != true, external.common.reusable == true
        {
            node.common.reusable = origin.common.reusable
            conflicts.append(propertyConflict("common.reusable", local: local, external: external))
        } else if combined.renderedComponentIDs.contains(edge.target), combined.kind != local.kind {
            if combined.kind.typeName != local.kind.typeName {
                if external.kind.typeName == combined.kind.typeName {
                    node = PenNode(id: id, common: external.common, kind: origin.kind, extras: origin.extras)
                    conflicts.append(propertyConflict("type", local: local, external: external))
                }
            } else if case let .ref(was) = origin.kind, case let .ref(now) = local.kind,
                      case let .ref(held) = combined.kind, case var .ref(data) = external.kind
            {
                if held.ref != now.ref, held.ref == data.ref, held.ref == edge.target {
                    conflicts.append(propertyConflict("kind.ref", local: local, external: external))
                    if data.descendants != was.descendants {
                        conflicts.append(propertyConflict("kind.descendants", local: local, external: external))
                    }
                    if data.rootOverrides != was.rootOverrides {
                        conflicts.append(propertyConflict("kind.rootOverrides", local: local, external: external))
                    }
                    if data.variant != was.variant {
                        conflicts.append(propertyConflict("kind.variant", local: local, external: external))
                    }
                    data = was
                } else {
                    conflicts += withdrawingDescendants(from: &data, origin: was, local: now, combined: held)
                    conflicts += withdrawingRootOverrides(from: &data, origin: was, local: now, combined: held)
                }
                node.kind = .ref(data)
            }
        }
        guard !conflicts.isEmpty else { return nil }

        let copy = EditableDocument(from: theirs.materialize())
        copy.nodes[id] = node
        copy.updateComponentRegistry(for: id)
        // A container given its kind back keeps declaring the list it declared; what the
        // file deleted from it stays deleted.
        if node.kind.canHaveChildren, base.children[id] != nil, copy.children[id] == nil {
            copy.children[id] = []
        }
        return (copy, conflicts)
    }

    /// Takes out of the external descendant overrides each key, or whole replacement,
    /// that names the target.
    private func withdrawingDescendants(
        from data: inout PenNode.RefData, origin: PenNode.RefData, local: PenNode.RefData, combined: PenNode.RefData
    ) -> [MergeConflict] {
        var overrides = data.descendants ?? [:]
        var conflicts: [MergeConflict] = []
        for (descendant, entry) in overrides.sorted(by: { $0.key < $1.key }) {
            let was = origin.descendants?[descendant]
            let now = local.descendants?[descendant]
            let held = combined.descendants?[descendant]
            if [entry, was, now].contains(where: { $0?.isObjectReplacement == true }) {
                guard held == entry, entry != was, held != now, namesTarget(.dictionary(entry.properties)) else { continue }
                overrides[descendant] = was
                conflicts.append(MergeConflict(
                    subject: .descendantOverride(nodeID: id, descendant: descendant, key: nil), kind: .wouldCloseComponentLoop,
                    base: was.map { .dictionary($0.properties) }, ours: now.map { .dictionary($0.properties) },
                    theirs: .dictionary(entry.properties)
                ))
                continue
            }
            var properties = entry.properties
            for key in withdrawnKeys(entry.properties, was: was?.properties, now: now?.properties, held: held?.properties) {
                properties[key] = was?.properties[key]
                conflicts.append(MergeConflict(
                    subject: .descendantOverride(nodeID: id, descendant: descendant, key: key), kind: .wouldCloseComponentLoop,
                    base: was?.properties[key], ours: now?.properties[key], theirs: entry.properties[key]
                ))
            }
            overrides[descendant] = properties.isEmpty && was == nil ? nil : PenDescendantOverride(properties: properties)
        }
        if !conflicts.isEmpty {
            data.descendants = overrides.isEmpty && origin.descendants == nil ? nil : overrides
        }
        return conflicts
    }

    /// Takes out of the external root overrides each key that names the target.
    private func withdrawingRootOverrides(
        from data: inout PenNode.RefData, origin: PenNode.RefData, local: PenNode.RefData, combined: PenNode.RefData
    ) -> [MergeConflict] {
        guard let entry = data.rootOverrides else { return [] }
        var overrides = entry
        var conflicts: [MergeConflict] = []
        for key in withdrawnKeys(entry, was: origin.rootOverrides, now: local.rootOverrides, held: combined.rootOverrides) {
            overrides[key] = origin.rootOverrides?[key]
            conflicts.append(MergeConflict(
                subject: .rootOverride(nodeID: id, key: key), kind: .wouldCloseComponentLoop,
                base: origin.rootOverrides?[key], ours: local.rootOverrides?[key], theirs: entry[key]
            ))
        }
        if !conflicts.isEmpty {
            data.rootOverrides = overrides.isEmpty && origin.rootOverrides == nil ? nil : overrides
        }
        return conflicts
    }

    /// The keys of one external override map to take out, sorted: those the merge holds
    /// as the file wrote them, over another value of the local side's, naming the target.
    private func withdrawnKeys(
        _ external: [String: AnyCodable], was: [String: AnyCodable]?, now: [String: AnyCodable]?, held: [String: AnyCodable]?
    ) -> [String] {
        external.keys.sorted().filter { key in
            guard let value = external[key] else { return false }
            return held?[key] == value && was?[key] != value && now?[key] != value && namesTarget(value)
        }
    }

    /// Whether an override value writes an instance of the edge's target.
    private func namesTarget(_ value: AnyCodable) -> Bool {
        PenNode.componentIDs(namedIn: [value]).contains(edge.target)
    }

    /// The conflict for one property of the node the merge keeps as the local side has it.
    private func propertyConflict(_ path: String, local: PenNode, external: PenNode) -> MergeConflict {
        MergeConflict(
            subject: .property(nodeID: id, path: path), kind: .wouldCloseComponentLoop,
            base: base.nodes[id].map { ThreeWayResolver.value(at: path, of: $0) },
            ours: ThreeWayResolver.value(at: path, of: local),
            theirs: ThreeWayResolver.value(at: path, of: external)
        )
    }
}
