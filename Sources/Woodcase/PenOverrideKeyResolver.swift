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
///   instance's `descendants`, or `children` written on the nested `ref` itself), and
///   into slots inside that.
/// - Any other node is the key of the innermost instance holding it, a `/`, then its id.
///   So `Mid/Place/Chip`, never `Mid/Chip`, and `Sub/Own` for a node of an instance
///   `Sub` the component wrote into a slot, never `Ins/Sub/Own`.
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

        /// A node the component wrote into a nested instance's slot: patched inside
        /// that slot's `children` before the nested instance expands.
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
        /// The node's own id.
        var id: String

        /// The key Pen keeps for the node.
        var key: String

        /// For a node another component wrote, where it is handed.
        var handOff: HandOff?

        /// The scope whose JSON wrote the node: 0 for the component itself.
        var writer: Int

        /// The scope whose expansion the node sits in: 0 for the component's own tree.
        var placement: Int
    }

    /// The scope the component itself writes.
    static let componentScope = 0

    /// Every node of the instance's expansion below the root, by Pen's key; the first
    /// in tree order where ids repeat.
    var entries: [String: Entry] = [:]

    /// Places a component's expansion so keys can be resolved against it.
    ///
    /// - Parameters:
    ///   - component: The component root the instance places, with its children.
    ///   - registry: Component id → component, for the instances nested inside it.
    ///   - loops: The registry's component loops, so the walk stops where the expansion
    ///     does; `nil` finds them.
    init(component: PenNode, registry: [String: PenNode], loops: ComponentLoopIndex? = nil) {
        var builder = Builder(registry: registry, loops: loops ?? ComponentLoopIndex(registry: registry))
        builder.placeRoot(component)
        entries = builder.entries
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
}
