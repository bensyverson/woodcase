//
//  EditPlanner+Override.swift
//  Woodcase
//

import Foundation

extension EditPlanner {
    /// Plans an ``EditIntent/override(_:unset:)``: a write into an instance's
    /// `descendants` map, or onto its root overrides.
    ///
    /// - Parameters:
    ///   - properties: The overrides to write, by property path or raw key.
    ///   - unset: The keys whose override is removed.
    ///   - target: The instance, or a node inside one.
    ///   - written: The address as written, for messages.
    ///   - document: The document, as it stands.
    /// - Returns: The plan, stored on the instance.
    /// - Throws: ``BatchError/overrideWithoutProperties(address:)``,
    ///   ``BatchError/overrideOutsideInstance(address:path:)``, ``EditingError`` or
    ///   ``EditRefusal``.
    static func planOverride(
        _ properties: [String: AnyCodable],
        unset: [String],
        at target: ResolvedNodeAddress,
        written: String,
        in document: EditableDocument
    ) throws -> EditPlan {
        guard !properties.isEmpty || !unset.isEmpty else {
            throw BatchError.overrideWithoutProperties(address: written)
        }
        try NodePropertyCodec.checkNoStoragePaths(properties, nodeID: target.targetID)
        let refID: String
        let descendantKey: String?
        switch target {
        case let .instanceDescendant(instance, key):
            (refID, descendantKey) = (instance, key)
        case let .node(id):
            // The instance's own address writes the component root's properties as this
            // instance shows them — `rootOverrides`, which the format spells as the ref
            // node's own non-reserved keys. Anything that is not an instance is a node
            // with storage of its own, and belongs to `set`.
            guard case .ref = document.node(id: id)?.kind else {
                throw BatchError.overrideOutsideInstance(address: written, path: document.namePath(of: target))
            }
            (refID, descendantKey) = (id, nil)
        }
        try refuseRetiredDashOffset(
            in: properties,
            stored: descendantKey.map { retiredDashOffset(inOverride: overrideEntry(of: refID, at: $0, in: document)) }
                ?? retiredDashOffset(on: document.node(id: refID)),
            address: written
        )
        // A key the component publishes as a parameter is routed to the node that
        // parameter names before the vocabularies are reconciled, so `label=Hi` and
        // `Body/Title content=Hi` produce the same descendants entry.
        let definition = descendantKey.map {
            document.patchedDefinitionNode(ofInstance: refID, descendantKey: $0)
        } ?? document.componentRoot(ofInstance: refID)
        let routed = try routing(properties, at: descendantKey, of: definition, in: document)
        let unsetKeys = unset.map { NodePropertyCodec.rawKey(for: $0) }

        var operations: [EditOperation] = []
        var divergences: [WriteDivergence] = routed.notes
        for group in routed.groups(keepingTarget: !unsetKeys.isEmpty) {
            // The two vocabularies meet here. The caller may write either —
            // `kind.content` or `content` — and the `descendants` map keys only the raw
            // one, so the write is translated rather than refused; the values then take
            // the same number-to-string rule a `set` gives them, judged against the node
            // inside the component the override will patch.
            let rawRequested = NodePropertyCodec.rawKeyed(group.props)
            // A spread the effects name is refused here if it is no number; it is stored in
            // the override's metadata, as a Woodcase-owned key is.
            let spreads = try NodePropertyCodec.splittingOverrideSpreads(rawRequested, nodeID: refID)
            let rawUnset = group.descendantKey == descendantKey ? unsetKeys : []
            // A Woodcase-owned key lives in the override's own metadata (rule 6): a
            // descendant's in its entry, the instance root's on the ref node itself.
            let requested: [String: AnyCodable]
            let keys: [String]
            if let entryKey = group.descendantKey, document.ownSlotContentKeys(ofInstance: refID).contains(entryKey) {
                (requested, keys) = slotContentWrite(rawRequested, unset: rawUnset)
            } else if let entryKey = group.descendantKey {
                (requested, keys) = NodePropertyCodec.foldingNaturalOverrideKeys(
                    rawRequested, unset: rawUnset, onto: overrideEntry(of: refID, at: entryKey, in: document)
                )
            } else {
                if let write = try rootNaturalWrite(
                    spreads.properties, unset: rawUnset, shadowSpread: spreads.shadowSpread, refID: refID, in: document
                ) {
                    operations.append(write)
                }
                requested = spreads.properties.filter { NodePropertyCodec.naturalOverrideKey($0.key) == nil }
                keys = rawUnset.filter { NodePropertyCodec.naturalOverrideKey($0) == nil }
                guard !requested.isEmpty || !keys.isEmpty else { continue }
            }
            let patched = group.descendantKey == descendantKey
                ? definition
                : group.descendantKey.flatMap {
                    document.patchedDefinitionNode(ofInstance: refID, descendantKey: $0)
                }
            let overrides = patched
                .map { NodePropertyCodec.coercingOverrides(requested, on: $0.kind) } ?? requested
            try refuseKeysNothingReads(overrides, on: patched, in: document)
            try NodePropertyCodec.checkAuthoredOverride(
                overrides, on: patched, refID: refID, descendantKey: group.descendantKey
            )
            // The Woodcase-owned keys folded into the entry's metadata — a text's spans
            // among them — are held to the shapes a set's are.
            if let entryKey = group.descendantKey, let metadata = overrides[NodePropertyCodec.rawKey(for: NodePropertyCodec.metadataPath)] {
                try NodePropertyCodec.checkAuthoredOverrideMetadata(
                    metadata, on: patched, nodeID: "\(refID)\(NodeAddress.separator)\(entryKey)"
                )
            }
            try checkOverrideValues(
                overrides, on: patched, refID: refID, descendantKey: group.descendantKey,
                written: written, in: document
            )
            let edit: EditOperation = group.descendantKey.map { key in
                .overrideDescendant(EditOperation.OverrideDescendant(
                    refNodeID: refID, descendantID: key, properties: overrides, unset: keys
                ))
            } ?? .overrideRoot(EditOperation.OverrideRoot(
                refNodeID: refID, properties: overrides, unset: keys
            ))
            // Content the instance wrote into its own slot takes no `descendants` key —
            // Pen drops one — so the write goes into the fill that holds it.
            if case let .overrideDescendant(override) = edit,
               let rewrite = try document.slotFillRewrite(of: override)
            {
                operations.append(.overrideDescendant(rewrite.operation))
                divergences.append(slotFillNote(override, landingIn: rewrite))
            } else if case let .overrideDescendant(override) = edit {
                operations.append(storedUnderPenKey(override, in: document))
            } else {
                operations.append(edit)
            }
            divergences += overrideDivergences(
                overrides, requested: requested,
                descendantKey: group.descendantKey, on: refID, in: document
            )
        }
        return EditPlan(
            operations: operations,
            targetID: refID,
            storage: .instanceOverride,
            divergences: divergences
        )
    }

    /// The operation, planned by expansion path, naming the key Pen keeps for the node.
    private static func storedUnderPenKey(
        _ operation: EditOperation.OverrideDescendant, in document: EditableDocument
    ) -> EditOperation {
        var stored = operation
        stored.descendantID = document.penKey(
            forDescendantPath: operation.descendantID, ofInstance: operation.refNodeID
        )
        return .overrideDescendant(stored)
    }

    /// The `descendants` entry an instance keeps for one node, as it stands.
    private static func overrideEntry(
        of refID: String, at key: String, in document: EditableDocument
    ) -> [String: AnyCodable] {
        guard case let .ref(data)? = document.node(id: refID)?.kind else { return [:] }
        return document.storedOverride(at: key, ofInstance: refID, in: data)?.properties ?? [:]
    }

    /// The write that stores an instance root's overrides of Woodcase-owned keys on the
    /// `ref` node's own `metadata.woodcase`, which expansion lays over the component root's
    /// key by key; `nil` when the override names none.
    ///
    /// A `null`, like an unset, removes the ref's key, so the root shows the component's:
    /// to draw a component's dash solid on one instance, override it with `[]`. The spreads
    /// the root's effects name (`shadowSpread`) are one more such key. The written
    /// metadata is held to the shapes a set's is.
    private static func rootNaturalWrite(
        _ properties: [String: AnyCodable], unset: [String], shadowSpread: AnyCodable?, refID: String,
        in document: EditableDocument
    ) throws -> EditOperation? {
        var writes = properties.compactMap { name, value in NodePropertyCodec.naturalOverrideKey(name).map { ($0, value) } }
        if let shadowSpread {
            writes.append((.shadowSpread, shadowSpread))
        }
        let removals = unset.compactMap(NodePropertyCodec.naturalOverrideKey)
        guard !writes.isEmpty || !removals.isEmpty, let ref = document.node(id: refID) else { return nil }
        var metadata = ref.common.metadata ?? PenMetadata(type: nil)
        for (key, value) in writes {
            metadata[woodcase: key] = value == .null ? Optional.none : value
        }
        for key in removals {
            metadata[woodcase: key] = nil
        }
        let written: AnyCodable = metadata.typedForWriting().map { .dictionary($0.object) } ?? .null
        // Held to the shapes a set is, against what the instance root shows.
        var shown = document.componentRoot(ofInstance: refID)
        let rootMetadata = PenMetadata.instanceRoot(of: shown?.common.metadata, under: ref.common.metadata)
        shown?.common.metadata = rootMetadata
        try NodePropertyCodec.checkAuthoredOverrideMetadata(written, on: shown, nodeID: refID)
        return .setProperties(EditOperation.SetProperties(
            nodeID: refID, properties: [NodePropertyCodec.metadataPath: written]
        )).normalized(in: document)
    }

    /// Refuses an override of a key the patched node's type has no room for, as `set`
    /// refuses the same key on a node of its own.
    ///
    /// Such an override would be stored and never read — a typo (`contnet`) that
    /// reports success is a plausible wrong answer — so it is refused with the error
    /// `set` throws, whose sentence leads with the near path. A key the node already
    /// carries is let through, as is a `type` replacement, which is judged whole, and a
    /// node whose vocabulary Woodcase does not know: an unknown type has no schema to
    /// judge a key against. A nested `ref` takes its own keys and, as root overrides,
    /// the keys of the component root it draws; a nested ref whose component this
    /// document cannot resolve, or a write that repoints it, is let through.
    ///
    /// - Parameters:
    ///   - overrides: The override's values, keyed by raw .pen key.
    ///   - patched: The node inside the component the override patches.
    ///   - document: The document, for a nested ref's component root.
    /// - Throws: ``EditingError/unknownProperty(nodeID:key:nodeType:)`` for the first
    ///   such key, in key order.
    private static func refuseKeysNothingReads(
        _ overrides: [String: AnyCodable], on patched: PenNode?, in document: EditableDocument
    ) throws {
        guard let patched, overrides[PenDescendantOverride.typeKey] == nil else { return }
        var accepted = NodePropertyCodec.rawKeys(acceptedBy: patched)
            .union(NodePropertyCodec.storedKeys(of: patched) ?? [])
        switch patched.kind {
        case .unknown: return
        case let .ref(data):
            guard overrides[NodePropertyCodec.rawKey(for: "kind.ref")] == nil,
                  document.reusableComponent(data.ref) != nil,
                  let root = document.componentNode(data.ref)
            else { return }
            if case .unknown = root.kind {
                return
            }
            accepted.formUnion(NodePropertyCodec.rawKeys(acceptedBy: root))
            accepted.formUnion(NodePropertyCodec.storedKeys(of: root) ?? [])
        default: break
        }
        for key in overrides.keys.sorted() where !accepted.contains(key) {
            throw EditingError.unknownProperty(nodeID: patched.id, key: key, nodeType: patched.kind.typeName)
        }
    }

    /// Holds an override's values to the same constraints, bindings and position rule a
    /// set is held to, judged against the node the override patches.
    ///
    /// A value equal to what the instance already shows is let through, as a set's is.
    private static func checkOverrideValues(
        _ overrides: [String: AnyCodable],
        on patched: PenNode?,
        refID: String,
        descendantKey: String?,
        written: String,
        in document: EditableDocument
    ) throws {
        guard let patched else { return }
        // A `type` key replaces the whole node, which is decoded whole and judged as the
        // node it becomes rather than key by key.
        guard overrides[PenDescendantOverride.typeKey] == nil else { return }
        let shown = try? NodePropertyCodec.encode(patched)
        let current: [String: AnyCodable] = if case let .dictionary(stored)? = shown {
            stored
        } else {
            [:]
        }
        try checkValues(
            overrides.keys.sorted().map { key in
                ValueWrite(
                    key: key,
                    field: NodePropertyCodec.fieldName(forRawKey: key),
                    value: overrides[key] ?? .null,
                    current: current[key]
                )
            },
            on: patched.kind,
            address: written,
            in: document
        )
        guard let descendantKey else { return }
        try checkPosition(
            PositionWrite(properties: overrides, vocabulary: .rawKey),
            of: PlacedNode(descendant: descendantKey, ofInstance: refID, in: document),
            address: written
        )
    }
}
