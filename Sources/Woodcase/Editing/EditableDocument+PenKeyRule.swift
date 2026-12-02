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
    /// - Returns: Pen's key; `path` when the instance's component holds no node there,
    ///   as for an unresolved import.
    func penKey(forDescendantPath path: String, ofInstance refNodeID: String) -> String {
        guard path.contains(NodeAddress.separator),
              let componentID = componentRoot(ofInstanceChain: [refNodeID])
        else { return path }
        return penKey(forDescendantPath: path, inComponent: componentID)
    }

    /// ``penKey(forDescendantPath:ofInstance:)``, for an instance already resolved to
    /// the component it places.
    func penKey(forDescendantPath path: String, inComponent componentID: String) -> String {
        guard path.contains(NodeAddress.separator) else { return path }
        return overrideKeyResolver(ofComponent: componentID)?.penKey(forPath: path) ?? path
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
        guard let descendants = data?.descendants, !descendants.isEmpty else { return nil }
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
        guard let componentID = componentRoot(ofInstanceChain: [refNodeID]) else { return nil }
        let resolver = overrideKeyResolver(ofComponent: componentID)
        let addressable = addressableDescendantKeys(ofInstance: refNodeID)
        if let path = resolver?.path(forKey: key), addressable.contains(path) {
            return path
        }
        // A path the component's own walk does not hold, such as one into a nested
        // `ref` the instance repoints.
        return addressable.first { (resolver?.penKey(forPath: $0) ?? $0) == key }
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

    /// Whether the expansion applies a key an instance's map holds, so that an edit may
    /// rewrite or remove its entry.
    ///
    /// An entry under a spelling Pen drops draws nothing, and is left in the file as
    /// written. An instance of a component this document cannot read, such as an
    /// unresolved import, has no key that can be judged, and answers `true`.
    ///
    /// - Parameters:
    ///   - key: The stored key.
    ///   - refNodeID: The instance's `ref` node id.
    /// - Returns: `false` for a dropped spelling.
    func appliesOverrideKey(_ key: String, ofInstance refNodeID: String) -> Bool {
        guard case let .ref(data)? = nodes[refNodeID]?.kind, reusableComponent(data.ref) != nil else { return true }
        return isPenOverrideKey(key, ofInstance: refNodeID)
    }

    /// Whether a key is one Pen keeps for a node this instance can override.
    func isPenOverrideKey(_ key: String, ofInstance refNodeID: String) -> Bool {
        if let path = descendantPath(forPenKey: key, ofInstance: refNodeID),
           !ownSlotContentKeys(ofInstance: refNodeID).contains(path)
        {
            return true
        }
        // The key list holds one path per node. A node it leaves out — content written
        // as a nested `ref`'s own `children` — is the component's to place, as is one
        // an alias writes into the component it names.
        guard let componentID = componentRoot(ofInstanceChain: [refNodeID]) else { return false }
        if overrideKeyResolver(ofComponent: componentID)?.target(of: key) != nil {
            return true
        }
        guard case let .ref(data)? = nodes[refNodeID]?.kind else { return false }
        return aliasKeyResolver(ofRef: data.ref)?.target(of: key) != nil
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
}
