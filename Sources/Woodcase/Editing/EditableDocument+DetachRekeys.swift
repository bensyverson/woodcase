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
        // A repoint inside a copy spells its `ref` as the expansion does, steps and all.
        let position = repoint.position.flatMap { $0.split(separator: NodeAddress.separator).map(String.init) }
        return [RepointMove(
            position: position, replacementID: repoint.replacementID, reach: reach, detachedInto: removed
        )]
    }

    /// The components among some nodes, and every component that renders one of them.
    func componentsReaching(_ nodeIDs: [String]) -> Set<String> {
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

    /// The stored `ref`s some detaches rewrite from outside, in document order, read from
    /// the document as it stands: the keys moved by the detaches of refs inside
    /// components, and by the repoints written out.
    ///
    /// The keys of a `ref` a fill detach overrides are read from it as the override
    /// leaves it, and the kind returned holds both (``PlannedFillDetach``). Where any
    /// key moves, every such `ref` is returned, its own keys moving or not.
    ///
    /// - Parameters:
    ///   - plans: The stored detaches.
    ///   - fills: The slot-fill detaches.
    ///   - skipped: Refs a detach or a delete takes, whose payloads are not rewritten.
    /// - Returns: Each ref's kind before and after, those whose keys do not move left
    ///   out; empty when no detach moves a key.
    func refsRekeyedFromOutside(
        by plans: [PlannedDetach], fills: [PlannedFillDetach] = [], besides skipped: Set<String> = []
    ) -> [RekeyedRef] {
        let rekeys = plans.compactMap(\.outsideRekey) + fills.flatMap(\.rekeys)
        // The moves known before any ref is read: of the repoints already written out.
        let planned = fills.flatMap(\.moves) + plans.flatMap(\.moves)
        guard !rekeys.isEmpty || !planned.isEmpty else { return [] }
        let skipped = skipped.union(plans.map(\.refID))
        let filled = kindsFilled(by: fills)
        let reader = rekeyReader()
        reader.componentRekeys = plans.compactMap { plan in
            guard case let .component(rekey) = plan.form, plan.outsideRekey != nil || !plan.moves.isEmpty
            else { return nil }
            return (rekey, rekeyScope(of: rekey.componentID))
        }
        let ids = nodeIDsInDocumentOrder().filter { !skipped.contains($0) }
        let read = { (id: String) in
            self.rekeyedKind(of: id, filled: filled[id], by: rekeys, reading: reader)
        }
        // A first reading finds the repoints the detaches write out, whose keys on any
        // ref the second then moves.
        reader.moves = planned
        for id in ids {
            _ = read(id)
        }
        reader.moves = planned + reader.found
        let written: [RekeyedRef] = ids.compactMap { id in
            guard let node = nodes[id], let after = read(id), filled[id] != nil || after != node.kind
            else { return nil }
            return RekeyedRef(refID: id, before: node.kind, after: after)
        }
        // A fill's target may exist only between a moved key and another fill, so once
        // any key moves, every filled ref is written with the rest, no target judged.
        let moves = written.contains { $0.after != filled[$0.refID] ?? $0.before }
        return moves ? written : []
    }

    /// A stored `ref`'s kind with its keys moved, or `nil` for any other node.
    ///
    /// - Parameters:
    ///   - id: The node.
    ///   - filled: Its kind as the fill detaches' overrides leave it, if any.
    ///   - rekeys: The detaches' rekeys.
    ///   - reader: The reading's state.
    private func rekeyedKind(
        of id: String, filled: PenNode.Kind? = nil, by rekeys: [DetachRekey], reading reader: DetachRekeyReader
    ) -> PenNode.Kind? {
        guard let node = nodes[id], case .ref = node.kind, case var .ref(data) = filled ?? node.kind
        else { return nil }
        reader.storedIn = id
        if let descendants = data.descendants {
            // A repoint is read on the ref as it stood, which its key still names.
            data.descendants = rekeying(descendants.mapValues(\.properties), of: node, by: rekeys, reading: reader) {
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
    ///
    /// - Parameters:
    ///   - rekeys: The detaches' rekeys.
    ///   - moves: The moves of the repoints already written out.
    func rekeying(by rekeys: [DetachRekey], moves: [RepointMove]) -> (AnyCodable) -> AnyCodable {
        let reader = rekeyReader(finding: rekeys, besides: moves)
        return { self.rekeying($0, by: rekeys, reading: reader) }
    }

    /// The repoints that moving the keys of a raw .pen value the document does not hold
    /// writes out.
    ///
    /// - Parameters:
    ///   - value: The value, such as another detach's copy.
    ///   - rekeys: The detaches' rekeys.
    ///   - moves: The moves of the repoints already written out.
    /// - Returns: The repoints, each placed as the value spells its repointing `ref`.
    func repointsWrittenOut(
        in value: AnyCodable, by rekeys: [DetachRekey], moves: [RepointMove]
    ) -> [FillInstanceDetacher.Repointed] {
        let reader = rekeyReader(finding: rekeys, besides: moves)
        _ = rekeying(value, by: rekeys, reading: reader)
        return reader.foundOutside
    }

    /// A reader holding the moves known, and those of the repoints the stored `ref`s
    /// have written out, ready to read a value the document does not hold.
    private func rekeyReader(finding rekeys: [DetachRekey], besides moves: [RepointMove]) -> DetachRekeyReader {
        let reader = rekeyReader()
        reader.moves = moves
        for id in nodeIDsInDocumentOrder() {
            _ = rekeyedKind(of: id, by: rekeys, reading: reader)
        }
        reader.moves += reader.found
        reader.storedIn = nil
        return reader
    }

    private func rekeyReader() -> DetachRekeyReader {
        DetachRekeyReader(cache: PenRefExpander.ResolverCache(loops: componentLoopIndex), taken: idsInUse)
    }
}
