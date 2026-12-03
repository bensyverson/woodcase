//
//  SlotFillPatch.swift
//  Woodcase
//

import Foundation

/// One override's change, carried into the slot fill that holds the node it names.
///
/// A slot fill is inline .pen JSON — a `children` value in a ref's `descendants` map —
/// so the node an instance wrote there has no storage of its own to patch. This finds it
/// in that JSON and changes it the way ``PenNodePatcher`` would have applied the
/// override, leaving every other byte of the fill as written. Working on the JSON rather
/// than a decoded ``PenNode`` is deliberate: a round trip through the model would
/// normalize the fill's other nodes, and the write is about one of them.
///
/// It is the mechanics only. Whether a key names content an instance wrote into its own
/// slot is ``EditableDocument/ownSlotContentKeys(ofInstance:)``'s answer; see
/// ``EditableDocument/slotFillRewrite(of:)``.
struct SlotFillPatch: Friendly {
    /// The keys the override writes, raw .pen names.
    var properties: [String: AnyCodable]

    /// The keys the override removes.
    var unset: [String]

    /// A fill found and rewritten: the `descendants` key that carries it, and the keys of
    /// that entry the change writes and removes.
    struct Rewritten: Friendly {
        /// The `descendants` key whose entry holds the node: a fill's, whose `children`
        /// hold it, or a replacement's, whose own `descendants` reach it.
        var key: String

        /// The entry's keys with the node changed: its `children`, or a replacing
        /// instance's `descendants`.
        var properties: [String: AnyCodable]

        /// The entry's keys the change leaves empty, and so removes.
        var unset: [String] = []
    }

    /// The JSON key naming a node.
    private static let idKey = "id"

    /// The JSON key holding a ref's overrides.
    private static let descendantsKey = "descendants"

    /// The JSON key holding a node's metadata.
    private static let metadataKey = "metadata"

    /// The `type` value of an instance.
    private static let refType = "ref"

    /// Rewrites the fill that holds the node a key names, among one ref's overrides.
    ///
    /// A fill keyed `Inn/Hole` holds nodes under the key prefix `Inn/`: the injected
    /// node's key is that prefix and its own id, however deep it sits in the fill. So a
    /// fill is a candidate when its key, less its last step, is a prefix of the steps.
    ///
    /// - Parameters:
    ///   - fills: The ref's `descendants` map, each entry's properties as JSON.
    ///   - steps: The key's `/`-separated steps.
    /// - Returns: The rewritten fill, or `nil` when no fill holds the node.
    ///
    /// An entry that replaces a node with an instance (`type: ref`) holds the nodes of the
    /// component it places under its own key: a node inside it is overridden in that
    /// entry's own `descendants`, as one inside an injected instance is.
    func rewrite(fills: [String: [String: AnyCodable]], steps: [String]) -> Rewritten? {
        for key in fills.keys.sorted() {
            guard let entry = fills[key] else { continue }
            let keySteps = key.split(separator: NodeAddress.separator).map(String.init)
            if entry[PenDescendantOverride.typeKey] == .string(Self.refType),
               steps.count > keySteps.count, steps.starts(with: keySteps),
               let patched = rewrite(entry, within: Array(steps.dropFirst(keySteps.count)))
            {
                let descendants = patched[Self.descendantsKey]
                return Rewritten(
                    key: key,
                    properties: descendants.map { [Self.descendantsKey: $0] } ?? [:],
                    unset: descendants == nil ? [Self.descendantsKey] : []
                )
            }
            guard case let .array(children)? = entry[PenNodePatcher.childrenKey] else { continue }
            let prefix = keySteps.dropLast()
            guard steps.count > prefix.count, steps.starts(with: prefix) else { continue }
            if let rewritten = rewrite(children, steps: Array(steps.dropFirst(prefix.count))) {
                return Rewritten(key: key, properties: [PenNodePatcher.childrenKey: .array(rewritten)])
            }
        }
        return nil
    }

    // MARK: - Private

    /// Rewrites the node the steps name within one list of node JSONs, searching the
    /// inline children of every non-instance node — an instance's nodes answer to a
    /// longer key.
    private func rewrite(_ nodes: [AnyCodable], steps: [String]) -> [AnyCodable]? {
        guard let first = steps.first else { return nil }
        var nodes = nodes
        for index in nodes.indices {
            guard case var .dictionary(node) = nodes[index] else { continue }
            if node[Self.idKey] == .string(first) {
                guard let patched = rewrite(node, within: Array(steps.dropFirst())) else { return nil }
                nodes[index] = .dictionary(patched)
                return nodes
            }
            guard node[PenDescendantOverride.typeKey] != .string(Self.refType),
                  case let .array(children)? = node[PenNodePatcher.childrenKey],
                  let rewritten = rewrite(children, steps: steps)
            else { continue }
            node[PenNodePatcher.childrenKey] = .array(rewritten)
            nodes[index] = .dictionary(node)
            return nodes
        }
        return nil
    }

    /// Applies the change to a found node, or — when steps remain — to what that node,
    /// an injected instance, holds.
    ///
    /// Inside an injected instance the remaining steps name either content *it* wrote
    /// into its own slot, rewritten into that fill in turn, or a node of its component,
    /// which is an ordinary key of its own `descendants`.
    private func rewrite(_ node: [String: AnyCodable], within rest: [String]) -> [String: AnyCodable]? {
        guard !rest.isEmpty else { return patched(node) }
        guard node[PenDescendantOverride.typeKey] == .string(Self.refType) else { return nil }

        var result = node
        var map: [String: AnyCodable] = [:]
        if case let .dictionary(existing)? = node[Self.descendantsKey] {
            map = existing
        }
        let fills = map.compactMapValues { value -> [String: AnyCodable]? in
            guard case let .dictionary(entry) = value else { return nil }
            return entry
        }
        if let inner = rewrite(fills: fills, steps: rest) {
            var entry = fills[inner.key] ?? [:]
            entry.merge(inner.properties) { _, new in new }
            for key in inner.unset {
                entry.removeValue(forKey: key)
            }
            map[inner.key] = .dictionary(entry)
        } else {
            let key = rest.joined(separator: String(NodeAddress.separator))
            let merged = EditableDocument.merging(properties, into: fills[key] ?? [:], removing: unset)
            map[key] = merged.isEmpty ? nil : .dictionary(merged)
        }
        result[Self.descendantsKey] = map.isEmpty ? nil : .dictionary(map)
        return result
    }

    /// The node with the change applied as ``PenNodePatcher`` applies an override: a
    /// `type` key replaces it whole, keeping its id; `metadata` is laid over the node's per
    /// entry (``PenMetadata/overlaying(_:onto:)``), a `null` removing one; any other key
    /// overwrites its own; then the unset keys go.
    private func patched(_ node: [String: AnyCodable]) -> [String: AnyCodable] {
        var result = node
        if properties[PenDescendantOverride.typeKey] != nil {
            result = properties
            result[Self.idKey] = node[Self.idKey]
        } else {
            result.merge(properties) { _, new in new }
            if let override = properties[Self.metadataKey] {
                result[Self.metadataKey] = Self.metadata(override, over: node[Self.metadataKey])
            }
        }
        for key in unset {
            result.removeValue(forKey: key)
        }
        return result
    }

    /// A node's metadata JSON with an override's laid over it, or `nil` when nothing is left.
    private static func metadata(_ override: AnyCodable, over base: AnyCodable?) -> AnyCodable? {
        let current: PenMetadata? = if case let .dictionary(object)? = base {
            PenMetadata(object: object)
        } else {
            nil
        }
        guard case let .dictionary(object) = PenMetadata.overlaying(override, onto: current) else { return nil }
        return PenMetadata(object: object).typedForWriting().map { .dictionary($0.object) }
    }
}
