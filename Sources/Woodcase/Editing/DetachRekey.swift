//
//  DetachRekey.swift
//  Woodcase
//

import Foundation

/// How detaching a `ref` that sits inside a component moves the keys that reached it, or
/// what it drew, from outside: the keys of the component's instances, and of every
/// instance that reaches them.
///
/// A key spells each instance it steps into (`Nested/Label`). The detach turns the `ref`
/// into a copy under new ids, so that step goes and the node after it takes its new id.
struct DetachRekey: Friendly {
    /// The detached instance, as a key's steps name it.
    var refID: String

    /// The id of the copy's root, which a key naming the instance itself takes.
    var rootID: String

    /// What follows the instance's step in a key, by expansion path and by Pen's key,
    /// → the new id of the node it reached.
    var tails: [String: String]

    /// The content the instance wrote itself that took a new id: written id → new id. A
    /// key names such a node without the instance's step.
    var content: [String: String]

    /// The detaches made in place inside the copy, whose keys move only where this one's
    /// do.
    var inner: [DetachRekey]

    /// What the placed component wrote in place of a node of a nested instance, which a key
    /// spells by the instances holding it and its own id (`Hhh/Rpl`, though its address is
    /// `Hhh/Nst`) → its id. A key addressed to the component the copy now sits in names it
    /// by that id alone.
    var held: [String: String] = [:]

    /// The components whose nested instances the detach expands in turn, being removed.
    var expandedInTurn: Set<String> = []

    /// The components whose instances can reach the detached `ref`: those holding it,
    /// and every component that renders one of them. A key of any other instance names
    /// other nodes, whatever ids it spells.
    var reach: Set<String> = []

    /// Reads what one detach does.
    ///
    /// - Parameters:
    ///   - refID: The instance, as keys name it.
    ///   - pathID: The instance's id as `endMapping` spells it; a replacement answers to
    ///     the id of the node it replaced.
    ///   - rootID: The copy's root, as keys name it.
    ///   - data: The instance's payload.
    ///   - endMapping: Expanded id or instance path → new id.
    ///   - resolver: The keys of the component the instance places, or `nil` when it
    ///     cannot be read.
    init(
        refID: String, pathID: String, rootID: String, data: PenNode.RefData,
        endMapping: [String: String], resolver: PenOverrideKeyResolver?
    ) {
        self.refID = refID
        self.rootID = rootID
        inner = []

        let separator = String(NodeAddress.separator)
        let prefix = pathID + separator
        var tails: [String: String] = [:]
        var held: [String: String] = [:]
        for (expanded, id) in endMapping where expanded.hasPrefix(prefix) {
            tails[String(expanded.dropFirst(prefix.count))] = id
        }
        for entry in (resolver?.entries ?? [:]).values {
            // What the placed component wrote itself, however deep, the copy now writes,
            // so it is keyed by its bare id: a new one, or for content of a nested
            // instance's slot the one it was written with.
            if entry.writer == PenOverrideKeyResolver.componentScope {
                let written = entry.key.split(separator: NodeAddress.separator).last.map(String.init) ?? entry.key
                let id = endMapping[prefix + entry.path]
                    ?? Self.fillAddress(of: written, under: entry.path, prefixedBy: prefix, in: endMapping)
                    ?? written
                tails[entry.path] = id
                tails[entry.key] = id
                let holders = entry.path.split(separator: NodeAddress.separator).dropLast()
                if !holders.isEmpty {
                    held[(holders + [Substring(written)]).joined(separator: separator)] = id
                }
            } else if let id = endMapping[prefix + entry.path] {
                tails[entry.key] = id
            }
        }
        self.tails = tails
        self.held = held

        var content: [String: String] = [:]
        for (key, override) in data.descendants ?? [:] {
            if override.properties["type"] != nil, case let .string(written)? = override.properties[SlotJSON.idKey],
               let id = tails[resolver?.path(forKey: key) ?? key]
            {
                content[written] = id
            }
            for written in Self.ids(in: .dictionary(override.properties)) {
                let ends = endMapping.filter { $0.key.hasPrefix(prefix) && $0.key.hasSuffix(separator + written) }
                if let id = ends.min(by: { $0.key < $1.key })?.value {
                    content[written] = id
                }
            }
        }
        // A key that stepped through the detached instance finds what the instance wrote
        // itself, a replacement's subtree included, by the id it was written with.
        for (written, id) in content where self.tails[written] == nil {
            self.tails[written] = id
        }
        self.content = content
    }

    /// A key, or the path a key spells, after the detach.
    ///
    /// - Parameter path: The steps, joined by `/`.
    /// - Returns: The path naming the same node, or `path` when the detach moves nothing
    ///   it names.
    func renaming(_ path: String) -> String {
        let separator = String(NodeAddress.separator)
        let steps = path.split(separator: NodeAddress.separator, omittingEmptySubsequences: false).map(String.init)
        guard let start = steps.firstIndex(of: refID) else {
            return steps.map { content[$0] ?? $0 }.joined(separator: separator)
        }
        let after = steps[(start + 1)...].joined(separator: separator)
        let plan = StructuralEditPlan(operations: [], renamedIDs: tails)
        let tail: String
        if after.isEmpty {
            tail = rootID
        } else if let id = held[after] {
            // The instances holding the node keep their steps, but for a key addressed to
            // the component the copy now sits in, which names the node by its id alone.
            let holders = after.split(separator: NodeAddress.separator).dropLast().joined(separator: separator)
            tail = start == 0 ? id : plan.renamed(holders) + separator + id
        } else {
            tail = plan.renamed(after)
        }
        let moved = (steps[..<start] + [tail]).joined(separator: separator)
        return inner.reduce(moved) { $1.renaming($0) }
    }

    /// The new id of a node a fill holds, when the end mapping spells it with the steps
    /// of the nodes between it and the slot, which a key's path leaves out
    /// (`Card/Slot/Frame/Leaf` where the key says `Slot/Leaf`).
    ///
    /// - Parameters:
    ///   - written: The id the node was written with.
    ///   - path: Its path as the placed component's override keys spell it.
    ///   - prefix: The instance's id and a separator, which the end mapping starts with.
    ///   - endMapping: Expanded id or instance path → new id.
    /// - Returns: The new id, or `nil` when the mapping holds no node written so below
    ///   the path's holders.
    private static func fillAddress(
        of written: String, under path: String, prefixedBy prefix: String, in endMapping: [String: String]
    ) -> String? {
        let separator = String(NodeAddress.separator)
        let holders = path.split(separator: NodeAddress.separator).dropLast().map { $0 + separator }.joined()
        let ends = endMapping.filter {
            $0.key.hasPrefix(prefix + holders) && $0.key.hasSuffix(separator + written)
        }
        return ends.min { $0.key.count == $1.key.count ? $0.key < $1.key : $0.key.count < $1.key.count }?.value
    }

    /// The ids of the nodes an entry writes into a slot, at any depth of its `children`.
    private static func ids(in entry: AnyCodable) -> [String] {
        guard case let .dictionary(object) = entry, case let .array(children)? = object[SlotJSON.childrenKey] else {
            return []
        }
        return children.flatMap { child in
            (SlotJSON.id(of: child).map { [$0] } ?? []) + ids(in: child)
        }
    }
}
