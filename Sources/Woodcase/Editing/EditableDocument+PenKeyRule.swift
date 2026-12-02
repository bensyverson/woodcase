//
//  EditableDocument+PenKeyRule.swift
//  Woodcase
//

import Foundation

/// Between the two spellings of a node inside an instance: the expansion path an address
/// uses, and the key Pen keeps for it in the `descendants` map
/// (``PenOverrideKeyResolver``). Every write stores Pen's key, and every read of an
/// instance's own map looks under it.
extension EditableDocument {
    /// The `descendants` key Pen keeps for a node of an instance.
    ///
    /// - Parameters:
    ///   - path: The node's expansion path below the instance, or Pen's key already.
    ///   - refNodeID: The instance's `ref` node id.
    /// - Returns: Pen's key; `path` when the document cannot say, as for an unresolved
    ///   import.
    func penKey(forDescendantPath path: String, ofInstance refNodeID: String) -> String {
        guard path.contains(NodeAddress.separator),
              let componentID = componentRoot(ofInstanceChain: [refNodeID]),
              let component = materializedComponent(componentID)
        else { return path }
        return PenOverrideKeyResolver.penKey(forPath: path, in: component)
    }

    /// The override an instance's own map holds for the node at an expansion path.
    ///
    /// - Parameters:
    ///   - path: The node's expansion path below the instance.
    ///   - refNodeID: The instance's `ref` node id.
    ///   - data: The instance's payload, as the caller reads it.
    /// - Returns: The entry under Pen's key, or `nil`. An entry under another spelling
    ///   of the path overrides nothing, and is not returned.
    func storedOverride(
        at path: String, ofInstance refNodeID: String, in data: PenNode.RefData?
    ) -> PenDescendantOverride? {
        guard let descendants = data?.descendants else { return nil }
        // Pen's key is always the tail of the path, so a map holding no tail of it needs
        // no component read.
        var tail = Substring(path)
        while descendants[String(tail)] == nil {
            guard let seam = tail.firstIndex(of: NodeAddress.separator) else { return nil }
            tail = tail[tail.index(after: seam)...]
        }
        return descendants[penKey(forDescendantPath: path, ofInstance: refNodeID)]
    }

    /// The expansion path of the node a `descendants` key of Pen's names.
    ///
    /// - Parameters:
    ///   - key: Pen's key.
    ///   - refNodeID: The instance's `ref` node id.
    /// - Returns: The path an address reaches the node by, or `nil` when the key names
    ///   no node of the instance.
    func descendantPath(forPenKey key: String, ofInstance refNodeID: String) -> String? {
        let tail = String(NodeAddress.separator) + key
        return addressableDescendantKeys(ofInstance: refNodeID).first { path in
            (path == key || path.hasSuffix(tail)) && penKey(forDescendantPath: path, ofInstance: refNodeID) == key
        }
    }

    /// An instance's `descendants`, as entries keyed by expansion path, for the walks
    /// that follow paths. An entry under another spelling than Pen's overrides nothing
    /// and is left out.
    func overridesByPath(ofInstance refNodeID: String, in data: PenNode.RefData) -> [String: [String: AnyCodable]] {
        var result: [String: [String: AnyCodable]] = [:]
        for (key, override) in data.descendants ?? [:]
            where penKey(forDescendantPath: key, ofInstance: refNodeID) == key
        {
            result[descendantPath(forPenKey: key, ofInstance: refNodeID) ?? key] = override.properties
        }
        return result
    }

    /// Whether a key is one Pen keeps for a node this instance can override.
    func isPenOverrideKey(_ key: String, ofInstance refNodeID: String) -> Bool {
        if let path = descendantPath(forPenKey: key, ofInstance: refNodeID),
           !ownSlotContentKeys(ofInstance: refNodeID).contains(path)
        {
            return true
        }
        // The key list holds one path per node. A node it leaves out — content written
        // as a nested `ref`'s own `children` — is the component's to place.
        guard let componentID = componentRoot(ofInstanceChain: [refNodeID]) else { return false }
        let registry = materializedComponents()
        guard let component = registry[componentID] else { return false }
        return PenOverrideKeyResolver(component: component, registry: registry, loops: componentLoopIndex)
            .target(of: key) != nil
    }

    /// What Pen calls the node a key it drops was evidently meant for.
    ///
    /// - Parameters:
    ///   - key: A key that is not Pen's.
    ///   - refNodeID: The instance's `ref` node id.
    /// - Returns: Pen's key and the node's expansion path, when exactly one overridable
    ///   node has the id the key ends in; `nil` otherwise.
    func penSpelling(ofDroppedKey key: String, ofInstance refNodeID: String) -> (key: String, path: String)? {
        guard let last = key.split(separator: NodeAddress.separator).last else { return nil }
        let own = ownSlotContentKeys(ofInstance: refNodeID)
        var spellings: [String: String] = [:]
        for path in addressableDescendantKeys(ofInstance: refNodeID)
            where !own.contains(path) && path.split(separator: NodeAddress.separator).last == last
        {
            spellings[penKey(forDescendantPath: path, ofInstance: refNodeID)] = path
        }
        guard spellings.count == 1, let found = spellings.first, found.key != key else { return nil }
        return (found.key, found.value)
    }

    /// One component with its children, from the store or an import.
    private func materializedComponent(_ componentID: String) -> PenNode? {
        (try? materializeSubtree(rootID: componentID)) ?? importedStore.expansionRegistry[componentID]
    }
}
