//
//  EditableDocument+Replacements.swift
//  Woodcase
//

import Foundation

/// The nodes an instance replaces outright through its `descendants` map.
///
/// An entry that names `type` is a whole node written in place of the component's node
/// under that id — most often a `type: ref`, which places another component there. Like a
/// slot fill it lives in no store, so every reader that has to agree with the expansion —
/// the address resolver, the tree walk, the override guard, the name path — asks here,
/// and reads it as the injected node it is (``EditableDocument/injectedNodes(insideInstances:)``).
public extension EditableDocument {
    /// The node an instance writes in place of one of its component's nodes, or `nil`
    /// when none does.
    ///
    /// A `descendants` entry that names `type` *replaces* the node outright
    /// (``PenDescendantOverride/isObjectReplacement``) — most often with a `type: ref`,
    /// which places another component there. Like a slot fill, the replacement lives in
    /// no store: it is the override's own JSON under the node's id, and it is what the
    /// expansion draws. It is read from the same two overrides as
    /// ``injectedChildren(of:insideInstances:)``, merged as ``PenRefExpander`` hands an
    /// outer one down: an outer replacement wins whole, and an outer patch lays its keys
    /// over an inner replacement.
    ///
    /// - Parameters:
    ///   - nodeID: The replaced node, by the id its instance's map keys it under.
    ///   - chain: The `ref` node ids it sits inside, outermost first.
    /// - Returns: The node the expansion puts there, or `nil` when no override replaces
    ///   it, or the node is not in the store.
    func replacementNode(of nodeID: String, insideInstances chain: [String]) -> PenNode? {
        guard let outermost = chain.first, let innermost = chain.last else { return nil }
        var override = refData(of: innermost, insideInstances: Array(chain.dropLast()))?.descendants?[nodeID]
        if chain.count > 1 {
            let crossKey = (chain.dropFirst() + [nodeID]).joined(separator: String(NodeAddress.separator))
            if let outer = storedOverride(
                at: crossKey, ofInstance: outermost, in: effectiveRefData(of: outermost, insideInstances: [])
            ) {
                override = if let inner = override, !outer.isObjectReplacement {
                    PenDescendantOverride(properties: inner.properties.merging(outer.properties) { _, new in new })
                } else {
                    outer
                }
            }
        }
        guard let override, override.isObjectReplacement, let stored = componentNode(nodeID) else { return nil }
        return PenNodePatcher.applyOverride(to: stored, override: override)
    }

    /// Whether the replacement ``replacementNode(of:insideInstances:)`` answers was
    /// written by the chain's outermost instance itself, as
    /// ``injectedChildrenAreOwn(of:insideInstances:)`` asks of a fill.
    ///
    /// - Parameters:
    ///   - nodeID: The replaced node, by the id its instance's map keys it under.
    ///   - chain: The `ref` node ids it sits inside, outermost first.
    /// - Returns: `true` when the outermost instance's own map replaces the node.
    func replacementIsOwn(of nodeID: String, insideInstances chain: [String]) -> Bool {
        guard let outermost = chain.first else { return false }
        let key = (chain.dropFirst() + [nodeID]).joined(separator: String(NodeAddress.separator))
        return storedOverride(
            at: key, ofInstance: outermost, in: effectiveRefData(of: outermost, insideInstances: [])
        )?.isObjectReplacement == true
    }
}
