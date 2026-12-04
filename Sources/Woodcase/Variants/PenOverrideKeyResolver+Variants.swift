//
//  PenOverrideKeyResolver+Variants.swift
//  Woodcase
//

import Foundation

extension PenOverrideKeyResolver {
    /// The name of the node the component itself wrote under a key.
    ///
    /// - Parameter key: Pen's key.
    /// - Returns: The name, or `nil` for no such node, one another component wrote, or
    ///   one with no name.
    func nameWritten(under key: String) -> String? {
        guard let entry = entries[key], entry.writer == Self.componentScope,
              let name = entry.name, !name.isEmpty
        else { return nil }
        return name
    }

    /// The key of the one node of the expansion with a name.
    ///
    /// - Parameter name: The name.
    /// - Returns: The key, or `nil` when no node or several have it.
    func onlyKey(named name: String) -> String? {
        let matches = entries.values.filter { $0.name == name }
        return matches.count == 1 ? matches.first?.key : nil
    }

    /// Whether the node under a key is an instance that draws a variant, or holds one: a
    /// path below it that the component as authored cannot place may still name a node
    /// once the instances along it have switched or carried it.
    ///
    /// - Parameter key: Pen's key.
    /// - Returns: `true` when paths below the key are the instance's to judge.
    func reachesVariants(below key: String) -> Bool {
        variantHolders.contains(key)
    }
}
