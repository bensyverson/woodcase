//
//  EditableDocument+DetachRekeys.swift
//  Woodcase
//

import Foundation

/// The keys a detach of a `ref` inside a component rewrites on other instances
/// (``DetachRekey``). Like the connector ends, they are rewritten by ordinary edits in the
/// same change, so a peer, an inverse and the undo ledger read them as any other.
extension EditableDocument {
    /// Whether a node is a component or sits inside one, so that instances may key
    /// through what it holds.
    func isInsideComponent(_ nodeID: String) -> Bool {
        ancestors(of: nodeID).contains { componentRegistry[$0] != nil }
    }

    /// How detaching a stored ref moves outside keys, or `nil` for one no instance can
    /// reach: a ref outside every component.
    ///
    /// - Parameters:
    ///   - refID: The ref being detached.
    ///   - endMapping: The detach's end mapping.
    func detachRekey(of refID: String, endMapping: [String: String]) -> DetachRekey? {
        guard isInsideComponent(refID), case let .ref(data)? = nodes[refID]?.kind,
              let rootID = endMapping[refID]
        else { return nil }
        let resolver = aliasKeyResolver(ofRef: data.ref)
            ?? componentRootID(of: data).flatMap(overrideKeyResolver(ofComponent:))
        // A detach that keeps the component leaves its root under the ref's id.
        let keeps = nodes[refID]?.common.reusable == true
        return DetachRekey(
            refID: refID, pathID: refID, rootID: keeps ? refID : rootID,
            data: data, endMapping: endMapping, resolver: resolver
        )
    }

    /// The stored `ref`s the detaches of refs inside components rewrite, in document
    /// order, read from the document as it stands.
    ///
    /// - Parameters:
    ///   - plans: The stored detaches.
    ///   - fills: The slot-fill detaches.
    ///   - skipped: Refs a detach or a delete takes, whose payloads are not rewritten.
    /// - Returns: Each ref's kind before and after; empty when no detach is inside a
    ///   component.
    func refsRekeyedFromOutside(
        by plans: [PlannedDetach], fills: [PlannedFillDetach] = [], besides skipped: Set<String> = []
    ) -> [RekeyedRef] {
        let rekeys = plans.compactMap(\.outsideRekey) + fills.flatMap(\.rekeys)
        guard !rekeys.isEmpty else { return [] }
        let skipped = skipped.union(plans.map(\.refID))
        var moved: [String: PenNode.Kind] = [:]
        for plan in plans {
            guard case let .component(rekey) = plan.form, plan.outsideRekey != nil else { continue }
            for ref in rekeyedRefs(by: rekey, besides: skipped) {
                moved[ref.refID] = ref.after
            }
        }
        return nodeIDsInDocumentOrder().compactMap { id in
            guard !skipped.contains(id), let node = nodes[id],
                  case var .ref(data) = moved[id] ?? node.kind
            else { return nil }
            if let descendants = data.descendants {
                data.descendants = rekeying(descendants.mapValues(\.properties), onInstanceOf: data.ref, by: rekeys) {
                    appliesOverrideKey($0, ofInstance: id)
                }.mapValues(PenDescendantOverride.init(properties:))
            }
            data.rootOverrides = data.rootOverrides?.mapValues { rekeying($0, by: rekeys) }
            let after = PenNode.Kind.ref(data)
            guard after != node.kind else { return nil }
            return RekeyedRef(refID: id, before: node.kind, after: after)
        }
    }

    /// The edits that rewrite the keys on other instances.
    func keyRewrites(for plans: [PlannedDetach], fills: [PlannedFillDetach] = []) -> [EditOperation] {
        refsRekeyedFromOutside(by: plans, fills: fills).map { ref in
            .updateKind(EditOperation.UpdateKind(nodeID: ref.refID, kind: ref.after))
        }
    }

    /// The edits that put those keys back, for an inverse.
    func keyRestores(for plans: [PlannedDetach], fills: [PlannedFillDetach] = []) -> [EditOperation] {
        refsRekeyedFromOutside(by: plans, fills: fills).map { ref in
            .updateKind(EditOperation.UpdateKind(nodeID: ref.refID, kind: ref.before))
        }
    }

    /// A raw .pen value with the keys of every `ref` written inside it moved.
    func rekeying(_ value: AnyCodable, by rekeys: [DetachRekey]) -> AnyCodable {
        switch value {
        case let .array(items):
            return .array(items.map { rekeying($0, by: rekeys) })
        case let .dictionary(object):
            var result = object.mapValues { rekeying($0, by: rekeys) }
            guard SlotJSON.isRef(object), case let .string(name)? = object[PenNodePatcher.refKey],
                  case let .dictionary(descendants)? = object[SlotJSON.descendantsKey]
            else { return .dictionary(result) }
            let map = descendants.compactMapValues { entry -> [String: AnyCodable]? in
                if case let .dictionary(properties) = entry {
                    properties
                } else {
                    nil
                }
            }
            let moved = rekeying(map, onInstanceOf: name, by: rekeys) {
                appliesFillKey($0, among: map, onInstanceOf: name)
            }
            result[SlotJSON.descendantsKey] = .dictionary(moved.mapValues(AnyCodable.dictionary))
            return .dictionary(result)
        default:
            return value
        }
    }

    /// One `descendants` map with its keys moved, those `applies` rejects left as written.
    ///
    /// An entry that repoints a detached ref has nothing left to repoint, so it becomes a
    /// replacement of the copy: the ref as it was written, with the entry over it, and
    /// the keys into what it showed instead as its own.
    private func rekeying(
        _ map: [String: [String: AnyCodable]], onInstanceOf _: String, by rekeys: [DetachRekey],
        applies: (String) -> Bool
    ) -> [String: [String: AnyCodable]] {
        var remaining = map
        var result: [String: [String: AnyCodable]] = [:]
        let separator = String(NodeAddress.separator)
        for key in map.keys.sorted() {
            guard let entry = remaining[key], entry["type"] == nil, entry[PenNodePatcher.refKey] != nil, applies(key),
                  let rekey = rekeys.first(where: { key.split(separator: NodeAddress.separator).last.map(String.init) == $0.refID }),
                  let node = nodes[rekey.refID], case var .dictionary(replacement)? = try? SlotJSON.json(of: node)
            else { continue }
            replacement.merge(entry) { _, new in new }
            replacement[SlotJSON.idKey] = .string(rekey.rootID)
            var own: [String: AnyCodable] = [:]
            for inside in map.keys where inside.hasPrefix(key + separator) {
                own[String(inside.dropFirst(key.count + 1))] = map[inside].map(AnyCodable.dictionary)
                remaining[inside] = nil
            }
            replacement[SlotJSON.descendantsKey] = own.isEmpty ? nil : .dictionary(own)
            remaining[key] = nil
            result[rekey.renaming(key)] = replacement
        }
        for (key, entry) in remaining.sorted(by: { $0.key < $1.key }) {
            guard applies(key) else {
                result[key] = entry
                continue
            }
            let moved = rekeys.reduce(key) { $1.renaming($0) }
            result[moved] = entry.mapValues { rekeying($0, by: rekeys) }
        }
        return result
    }
}
