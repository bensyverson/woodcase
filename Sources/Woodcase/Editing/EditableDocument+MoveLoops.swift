//
//  EditableDocument+MoveLoops.swift
//  Woodcase
//

import Foundation

/// The loops a move could close: in the document as it reads, and in the tree a
/// collaborative document replicates, which still links a node through a container a
/// collaborator deleted while the document shows it at the root.
extension EditableDocument {
    /// The nodes from a would-be parent up to the node about to move under it, when the
    /// document holds that parent inside the node.
    ///
    /// - Parameters:
    ///   - nodeID: The node moving.
    ///   - parentID: Its would-be parent.
    /// - Returns: The parent and the nodes between it and `nodeID`, both ends but the
    ///   node itself; `nil` when the move closes no loop.
    func loop(moving nodeID: String, under parentID: String) -> [String]? {
        Self.chain(from: parentID, to: nodeID) { parents[$0] }
    }

    /// ``loop(moving:under:)`` as the replicated tree holds it; `nil` outside
    /// collaborative mode.
    ///
    /// Every peer would refuse such a move, so the author must not apply it.
    ///
    /// - Parameters:
    ///   - nodeID: The node moving.
    ///   - parentID: Its would-be parent.
    /// - Returns: The chain, or `nil` when the tree accepts the move.
    func replicatedLoop(moving nodeID: String, under parentID: String) -> [String]? {
        guard let tree = crdtDocument?.treeMove else { return nil }
        return Self.chain(from: parentID, to: nodeID) { tree.parentMap[$0] ?? nil }
    }

    private static func chain(from start: String, to end: String, parent: (String) -> String?) -> [String]? {
        var chain: [String] = []
        var seen: Set<String> = []
        var current: String? = start
        while let id = current, seen.insert(id).inserted {
            if id == end {
                return chain
            }
            chain.append(id)
            current = parent(id)
        }
        return nil
    }
}
