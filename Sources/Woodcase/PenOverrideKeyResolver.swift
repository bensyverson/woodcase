//
//  PenOverrideKeyResolver.swift
//  Woodcase
//

import Foundation

/// Resolves the keys of an instance's `descendants` map the way Pen does.
///
/// Pen keeps exactly one key per node, and drops every other spelling when it saves
/// (pen CLI 0.3.22, `project/2026-12-02-slot-override-keys-0.3.22.md`). Which one
/// depends on who *wrote* the node — the component the instance places, or a component
/// nested inside it:
///
/// - A node the component itself wrote, however deep, is its bare id: its own tree, the
///   content it writes into a nested instance's slot (a `children` entry in that
///   instance's `descendants`, or `children` written on the nested `ref` itself), a
///   node it writes in place of another (a `descendants` entry naming `type`), and
///   what it writes inside either.
/// - Any other node is the key of the innermost instance holding it, a `/`, then its id.
///   So `Mid/Place/Chip`, never `Mid/Chip`, and `Sub/Own` for a node of an instance
///   `Sub` the component wrote into a slot, never `Ins/Sub/Own`.
///
/// A replacement is keyed by its own id, though an address names it by the id of the
/// node it replaced: ``Entry/path`` records that spelling.
///
/// A component root has no key: the instance's own properties override it. Content an
/// instance writes into a slot *itself* is outside the rule too: Pen does not let an
/// instance's own keys name it, so the walk leaves it out. The walk also reads each
/// nested `ref` as authored — an instance that repoints a nested ref is followed only
/// as far as the registry chain goes.
struct PenOverrideKeyResolver: Friendly {
    /// Where the node a key names sits.
    enum Site: Friendly {
        /// A node of the component's own tree: patched before the instance expands.
        case component

        /// A node the component wrote into a nested instance's slot, or in place of one
        /// of its nodes: patched where that instance's map writes it, before the nested
        /// instance expands.
        case slotContent

        /// A node another component wrote: handed to the outermost instance on its key,
        /// which applies it before its own nested refs expand.
        case nested
    }

    /// The node a key names.
    struct Target: Friendly {
        /// The key Pen keeps for the node.
        var canonicalKey: String

        /// Where the node sits.
        var site: Site
    }

    /// The nested instance a key is handed to, and the node's key among its own.
    struct HandOff: Friendly {
        /// The id of the instance, which the component wrote.
        var instanceID: String

        /// The key Pen keeps for the node in that instance's map.
        var key: String
    }

    /// One node placed in the instance's expansion.
    struct Entry: Friendly {
        /// The key Pen keeps for the node.
        var key: String

        /// The node's expansion path below the instance: every instance id down to it,
        /// then its id there. A replacement answers to the id of the node it replaced.
        var path: String

        /// For a node another component wrote, where it is handed.
        var handOff: HandOff?

        /// The scope whose JSON wrote the node: 0 for the component itself.
        var writer: Int

        /// The scope whose expansion the node sits in: 0 for the component's own tree.
        var placement: Int

        /// The node's name.
        var name: String?
    }

    /// The scope the component itself writes.
    static let componentScope = 0

    /// Every node of the instance's expansion below the root, by Pen's key; the first
    /// in tree order where ids repeat.
    private(set) var entries: [String: Entry] = [:]

    /// Pen's key for each expansion path.
    private var keys: [String: String] = [:]

    /// The keys of the instances that draw a variant, or hold one that does.
    private(set) var variantHolders: Set<String> = []

    /// Places a component's expansion so keys can be resolved against it.
    ///
    /// - Parameters:
    ///   - component: The component root the instance places, with its children.
    ///   - registry: Component id → component, for the instances nested inside it.
    ///   - loops: The registry's component loops, so the walk stops where the expansion
    ///     does; `nil` finds them.
    init(component: PenNode, registry: [String: PenNode], loops: ComponentLoopIndex? = nil) {
        self.init(component: component, loops: loops ?? ComponentLoopIndex(registry: registry)) { registry[$0] }
    }

    /// Places a component's expansion, reading the components nested inside it only as
    /// the walk reaches them.
    ///
    /// - Parameters:
    ///   - component: The component root the instance places, with its children.
    ///   - loops: The registry's component loops.
    ///   - lookup: The component an id names, with its children, or `nil`.
    init(component: PenNode, loops: ComponentLoopIndex, lookup: (String) -> PenNode?) {
        var builder = Builder(loops: loops)
        builder.placeRoot(component, lookup: lookup)
        entries = builder.entries
        keys = builder.keys
        variantHolders = builder.variantHolders
    }

    /// The node a `descendants` key names, or `nil` when Pen would drop the key.
    ///
    /// - Parameter key: The key as written.
    /// - Returns: The node, or `nil`.
    func target(of key: String) -> Target? {
        guard let entry = entries[key] else { return nil }
        let site: Site = if entry.writer != Self.componentScope {
            .nested
        } else if entry.placement == Self.componentScope {
            .component
        } else {
            .slotContent
        }
        return Target(canonicalKey: entry.key, site: site)
    }

    /// Where a key naming a node another component wrote is handed.
    ///
    /// - Parameter key: Pen's key.
    /// - Returns: The nested instance and the key it takes, or `nil` for any other key.
    func handOff(of key: String) -> HandOff? {
        entries[key]?.handOff
    }

    /// The key Pen keeps for the node at an expansion path.
    ///
    /// A path the component's expansion does not hold, such as one into a nested `ref`
    /// the instance repoints, is spelled from the key of the deepest node on it that
    /// the expansion does hold.
    ///
    /// - Parameter path: The path below the instance, steps joined by `/`.
    /// - Returns: The key; `path` itself when no node on it is placed.
    func penKey(forPath path: String) -> String {
        var end = path.endIndex
        while true {
            if let key = keys[String(path[..<end])] {
                return key + String(path[end...])
            }
            guard let seam = path[..<end].lastIndex(of: NodeAddress.separator) else { return path }
            end = seam
        }
    }

    /// The expansion path of the node a key of Pen's names.
    ///
    /// - Parameter key: Pen's key.
    /// - Returns: The path below the instance, or `nil` when Pen would drop the key.
    func path(forKey key: String) -> String? {
        entries[key]?.path
    }

    /// Whether the expansion applies one key of a `descendants` map written on an
    /// instance of this component: Pen keeps it, or it is a path into a nested `ref`
    /// the same map repoints, which Woodcase follows.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - map: The whole map, as raw entries.
    /// - Returns: `false` for an entry that draws nothing.
    func applies(_ key: String, among map: [String: [String: AnyCodable]]) -> Bool {
        if target(of: key) != nil {
            return true
        }
        let steps = key.split(separator: NodeAddress.separator, maxSplits: 1).map(String.init)
        guard steps.count == 2, let repoint = map[steps[0]] else { return false }
        return repoint[PenDescendantOverride.typeKey] == nil && repoint[PenNodePatcher.refKey] != nil
    }
}
