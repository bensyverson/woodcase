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
        return scoping(DetachRekey(
            refID: refID, pathID: refID, rootID: rootID,
            data: data, endMapping: endMapping, resolver: resolver
        ), to: refID)
    }

    /// A detach's rekey with ``DetachRekey/reach`` read from where the detach happens.
    ///
    /// - Parameters:
    ///   - rekey: The rekey.
    ///   - nodeID: The stored node detached, or holding the fill detached.
    func scoping(_ rekey: DetachRekey, to nodeID: String) -> DetachRekey {
        var result = rekey
        result.reach = componentsReaching([nodeID] + ancestors(of: nodeID))
        return result
    }

    /// How the keys naming a repointed node move: those of the instances of every
    /// component holding the repointing `ref`.
    ///
    /// - Parameters:
    ///   - repoint: Where such a key ends, and the replacement's id.
    ///   - nodeID: The stored node that is, or whose overrides write, the repointing
    ///     `ref`.
    ///   - removed: For a repoint a delete detaches, the components it removes
    ///     (``RepointMove/detachedInto``).
    /// - Returns: The moves; empty where no instance can key the node.
    func repointMoves(
        of repoint: FillInstanceDetacher.Repointed, storedIn nodeID: String, detachedInto removed: Set<String> = []
    ) -> [RepointMove] {
        // The node itself counts: a reusable `ref` is a component, and may write the
        // repointing `ref` in a slot fill.
        let reach = componentsReaching([nodeID] + ancestors(of: nodeID))
        guard !reach.isEmpty else { return [] }
        return [RepointMove(
            position: repoint.position, replacementID: repoint.replacementID, reach: reach, detachedInto: removed
        )]
    }

    /// The components among some nodes, and every component that renders one of them.
    private func componentsReaching(_ nodeIDs: [String]) -> Set<String> {
        var reach: Set<String> = []
        var pending = nodeIDs.filter { componentRegistry[$0] != nil }
        while let component = pending.popLast() {
            guard reach.insert(component).inserted else { continue }
            for referrer in componentReferrers.referrers(of: component) {
                pending += ([referrer] + ancestors(of: referrer)).filter { componentRegistry[$0] != nil }
            }
        }
        return reach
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
        let fillMoves = fills.flatMap(\.moves)
        // The moves known before any ref is read: of the repoints already detached.
        let planned = fillMoves + rekeys.flatMap(\.moves)
        guard !rekeys.isEmpty || !fillMoves.isEmpty else { return [] }
        let skipped = skipped.union(plans.map(\.refID))
        var moved: [String: PenNode.Kind] = [:]
        for plan in plans {
            guard case let .component(rekey) = plan.form, plan.outsideRekey != nil else { continue }
            for ref in rekeyedRefs(by: rekey, besides: skipped) {
                moved[ref.refID] = ref.after
            }
        }
        let reader = rekeyReader()
        let ids = nodeIDsInDocumentOrder().filter { !skipped.contains($0) }
        // A first reading finds the repoints the detaches write out, whose keys on any
        // ref the second then moves.
        reader.moves = planned
        for id in ids {
            _ = rekeyedKind(of: id, from: moved[id], by: rekeys, reading: reader)
        }
        reader.moves = planned + reader.found
        return ids.compactMap { id in
            guard let node = nodes[id], let after = rekeyedKind(of: id, from: moved[id], by: rekeys, reading: reader),
                  after != node.kind
            else { return nil }
            return RekeyedRef(refID: id, before: node.kind, after: after)
        }
    }

    /// A stored `ref`'s kind with its keys moved, or `nil` for any other node.
    private func rekeyedKind(
        of id: String, from kind: PenNode.Kind?, by rekeys: [DetachRekey], reading reader: RekeyReader
    ) -> PenNode.Kind? {
        guard let node = nodes[id], case var .ref(data) = kind ?? node.kind else { return nil }
        reader.storedIn = id
        if let descendants = data.descendants {
            let host = PenNode(id: node.id, common: node.common, kind: .ref(data), extras: node.extras)
            data.descendants = rekeying(descendants.mapValues(\.properties), of: host, by: rekeys, reading: reader) {
                appliesOverrideKey($0, ofInstance: id)
            }.mapValues(PenDescendantOverride.init(properties:))
        }
        data.rootOverrides = data.rootOverrides?.mapValues { rekeying($0, by: rekeys, reading: reader) }
        return .ref(data)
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

    /// Moves the keys of every `ref` written inside raw .pen values the document does
    /// not hold yet, such as the copies of other detaches.
    func rekeying(by rekeys: [DetachRekey]) -> (AnyCodable) -> AnyCodable {
        let reader = rekeyReader()
        reader.moves = rekeys.flatMap(\.moves)
        for id in nodeIDsInDocumentOrder() {
            _ = rekeyedKind(of: id, from: nil, by: rekeys, reading: reader)
        }
        reader.moves += reader.found
        reader.storedIn = nil
        return { self.rekeying($0, by: rekeys, reading: reader) }
    }

    /// What reading a repoint needs, built once per rewrite, and the moves the repoints
    /// read make.
    private final class RekeyReader {
        /// The override-key resolvers.
        let cache: PenRefExpander.ResolverCache

        /// The ids no replacement may take.
        let taken: Set<String>

        /// The moves the keys read now take.
        var moves: [RepointMove] = []

        /// The moves of the repoints written out so far.
        var found: [RepointMove] = []

        /// The stored node being read, or `nil` for a value the document does not hold.
        var storedIn: String?

        /// Component id → component, once a repoint asks.
        var registry: [String: PenNode]?

        init(cache: PenRefExpander.ResolverCache, taken: Set<String>) {
            self.cache = cache
            self.taken = taken
        }
    }

    private func rekeyReader() -> RekeyReader {
        RekeyReader(cache: PenRefExpander.ResolverCache(loops: componentLoopIndex), taken: idsInUse)
    }

    /// Component id → component, materialized only for a document that repoints.
    private func components(for reader: RekeyReader) -> [String: PenNode] {
        let registry = reader.registry ?? materializedComponents()
        reader.registry = registry
        return registry
    }

    /// A raw .pen value with the keys of every `ref` written inside it moved.
    private func rekeying(_ value: AnyCodable, by rekeys: [DetachRekey], reading reader: RekeyReader) -> AnyCodable {
        switch value {
        case let .array(items):
            return .array(items.map { rekeying($0, by: rekeys, reading: reader) })
        case let .dictionary(object):
            var result = object.mapValues { rekeying($0, by: rekeys, reading: reader) }
            guard SlotJSON.isRef(object), case let .string(name)? = object[PenNodePatcher.refKey],
                  case let .dictionary(descendants)? = object[SlotJSON.descendantsKey],
                  let host = SlotJSON.node(from: value)
            else { return .dictionary(result) }
            let map = descendants.compactMapValues { entry -> [String: AnyCodable]? in
                if case let .dictionary(properties) = entry {
                    properties
                } else {
                    nil
                }
            }
            let moved = rekeying(map, of: host, by: rekeys, reading: reader) {
                appliesFillKey($0, among: map, onInstanceOf: name)
            }
            result[SlotJSON.descendantsKey] = .dictionary(moved.mapValues(AnyCodable.dictionary))
            return .dictionary(result)
        default:
            return value
        }
    }

    /// The id a repoint's replacement takes: its own, as every node of a .pen file has,
    /// derived from the entry as a detach derives its ids.
    private func replacementID(for key: String, of hostID: String, reading reader: RekeyReader) -> String {
        let address = hostID + String(NodeAddress.separator) + key
        let stand = PenNode(id: address, common: .init(), kind: .frame(.init()))
        return SubtreeIDPlan.detaching(stand, refID: address, replica: crdtDocument?.peerID, avoiding: reader.taken)
            .applied(to: stand).id
    }

    /// One `descendants` map with its keys moved, those `applies` rejects left as written.
    ///
    /// An entry that repoints a `ref` the detach turns into plain nodes has nothing left
    /// to repoint, so it becomes the replacement that draws the same
    /// (``RepointReplacement``).
    private func rekeying(
        _ map: [String: [String: AnyCodable]], of host: PenNode, by rekeys: [DetachRekey],
        reading reader: RekeyReader, applies: (String) -> Bool
    ) -> [String: [String: AnyCodable]] {
        guard case let .ref(data) = host.kind else { return map }
        let reaching = rekeys.filter { $0.reach.contains(data.ref) }
        let detaching = { (key: String) in reaching.reduce(key) { $1.renaming($0) } }
        let renamed = { (key: String) in
            RepointMove.moving(key, ofInstanceOf: data.ref, by: reader.moves, renaming: detaching) ?? detaching(key)
        }
        var remaining = map
        var result: [String: [String: AnyCodable]] = [:]
        for key in map.keys.sorted() where !reaching.isEmpty || !reader.moves.isEmpty {
            guard remaining[key] != nil, applies(key),
                  let target = data.descendants?[key].flatMap({ RepointReplacement.target(of: $0.properties) }),
                  let repoint = RepointReplacement(
                      key: key, of: host, registry: components(for: reader), cache: reader.cache
                  )
            else { continue }
            let steps = key.split(separator: NodeAddress.separator).map(String.init)
            let stranded = RepointMove.strands(
                repointOf: target, under: key, ofInstanceOf: data.ref, in: reader.moves
            )
            let detached = stranded || reaching.contains { rekey in
                steps.last == rekey.refID
                    || (steps.contains(rekey.refID) && rekey.expandedInTurn.contains(repoint.previous))
            }
            guard detached else { continue }
            // Derived from the key before any repoint under it moves it, so that every
            // reading derives the same id.
            let id = replacementID(for: detaching(key), of: host.id, reading: reader)
            if let storedIn = reader.storedIn {
                reader.found += repointMoves(
                    of: .init(position: repoint.position, replacementID: id), storedIn: storedIn
                )
            }
            var replacement: [String: AnyCodable] = repoint.entry
            if case let .dictionary(inside) = rekeying(.dictionary(repoint.entry), by: rekeys, reading: reader) {
                replacement = inside
            }
            replacement[SlotJSON.idKey] = .string(id)
            for taken in repoint.consumed + [key] {
                remaining[taken] = nil
            }
            result[renamed(key)] = replacement
        }
        for (key, entry) in remaining.sorted(by: { $0.key < $1.key }) {
            guard applies(key) else {
                result[key] = entry
                continue
            }
            result[renamed(key)] = entry.mapValues { rekeying($0, by: rekeys, reading: reader) }
        }
        return result
    }
}
