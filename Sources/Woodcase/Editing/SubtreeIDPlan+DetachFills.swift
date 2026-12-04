//
//  SubtreeIDPlan+DetachFills.swift
//  Woodcase
//

import Foundation

/// The ids a detach derives for the nodes in the slot fills its copy holds, and for the
/// nodes its instances write in place of others.
///
/// A fill, or a replacement, is inline JSON inside a `ref`'s `descendants`, so ``SubtreeIDPlan`` — which
/// renames the nodes of the inline tree — never reaches it. Left as written, the copy
/// repeats every id the component's own fills carry, and Pen renames a repeated id on
/// load, document-wide, so a key that names the node stops resolving
/// (`project/2026-09-26-slot-override-keys.md`, rule 6).
extension SubtreeIDPlan {
    /// The new ids of the nodes in an expansion's fills.
    struct FillRenaming: Friendly {
        /// Written id → derived id, for the JSON rewrite (``SlotJSON/applyingFillRenames(_:to:)``).
        var ids: [String: String] = [:]

        /// Expanded address (`Card1/Slot/Content`) → derived id, which the detach's
        /// end mapping takes in beside the inline nodes'.
        var addresses: [String: String] = [:]
    }

    /// Plans the new ids of the nodes in the fills of an expansion that would repeat one
    /// the document holds, as ``detaching(_:refID:replica:avoiding:)`` plans its inline ones.
    ///
    /// A fill's nodes keep the id they were written with unless another still holds it, so
    /// a key that names one stays as written wherever its copy is the only holder.
    ///
    /// - Parameters:
    ///   - expanded: The expansion.
    ///   - refID: The ref being detached.
    ///   - replica: The collaborative replica doing the detach, or `nil`.
    ///   - taken: Ids no derived id may take: the document's, and the plan's own.
    ///   - held: The ids written in fills that stay, which this copy's are added to.
    /// - Returns: The renaming; empty for an expansion that repeats none.
    static func detachingFills(
        in expanded: PenNode, refID: String, replica: PeerID? = nil, avoiding taken: Set<String>,
        holding held: inout Set<String>
    ) -> FillRenaming {
        let namespace = replica.map { "\($0.rawValue)/\(refID)" } ?? refID
        var renaming = FillRenaming()
        var used = taken.union(held)
        var pending: [PenNode] = [expanded]
        var written: [(address: String, id: String)] = []
        while let node = pending.popLast() {
            pending.append(contentsOf: node.kind.inlineChildren.reversed())
            guard case let .ref(data) = node.kind, let descendants = data.descendants else { continue }
            for key in descendants.keys.sorted() {
                guard let entry = descendants[key]?.properties else { continue }
                written += fillNodes(of: entry, key: key, host: node.id)
            }
        }
        for (address, id) in written where renaming.ids[id] == nil {
            guard held.contains(id) else {
                held.insert(id)
                continue
            }
            let derived = derivedID(for: id, namespace: namespace, avoiding: used)
            used.insert(derived)
            held.insert(derived)
            renaming.ids[id] = derived
            renaming.addresses[address] = derived
        }
        return renaming
    }

    /// The ids a ref's `descendants` write into fills and in place of nodes, at every depth.
    ///
    /// - Parameter node: The node; one that is not a ref writes none.
    static func writtenIDs(by node: PenNode) -> [String] {
        guard case let .ref(data) = node.kind, let descendants = data.descendants else { return [] }
        return descendants.keys.sorted().flatMap { key in
            descendants[key].map { fillNodes(of: $0.properties, key: key, host: node.id).map(\.id) } ?? []
        }
    }

    /// The address and written id of every node a `descendants` entry writes into a fill,
    /// at every depth, in tree order.
    ///
    /// - Parameters:
    ///   - entry: The entry's raw properties.
    ///   - key: Its key in the instance's map: the steps but the last lead to the node it
    ///     fills.
    ///   - host: The instance's address.
    private static func fillNodes(
        of entry: [String: AnyCodable], key: String, host: String
    ) -> [(address: String, id: String)] {
        let separator = String(NodeAddress.separator)
        var steps = key.split(separator: NodeAddress.separator, omittingEmptySubsequences: false).map(String.init)
        let last = steps.removeLast()
        let base = host + separator + steps.map { $0 + separator }.joined()
        // A node written over another answers to the address of the node it replaced.
        if entry[PenDescendantOverride.typeKey] != nil {
            return fillNodes(of: .dictionary(entry), base: base, addressedAs: last)
        }
        guard let fill = SlotJSON.children(of: entry) else { return [] }
        return fill.flatMap { fillNodes(of: $0, base: base) }
    }

    /// One node written into a fill or over another node, then everything it holds.
    private static func fillNodes(
        of value: AnyCodable, base: String, addressedAs addressID: String? = nil
    ) -> [(address: String, id: String)] {
        guard case let .dictionary(node) = value else { return [] }
        let separator = String(NodeAddress.separator)
        let written = SlotJSON.id(of: value)
        guard let addressed = addressID ?? written else { return [] }
        let address = base + addressed
        var result = written.map { [(address: address, id: $0)] } ?? []
        for child in SlotJSON.children(of: node) ?? [] {
            result += fillNodes(of: child, base: address + separator)
        }
        if case let .dictionary(map)? = node[SlotJSON.descendantsKey] {
            for key in map.keys.sorted() {
                guard case let .dictionary(entry)? = map[key] else { continue }
                result += fillNodes(of: entry, key: key, host: address)
            }
        }
        return result
    }
}
