//
//  DocumentSession+StructuralObjections.swift
//  Woodcase
//

import Foundation

/// What stops a history step whose effect reaches past the node it names: into a
/// subtree, round a loop, or over a node's children.
extension DocumentSession {
    /// What stops a move back that would now close a loop, in the document or in the
    /// replicated tree: whoever placed a node of the loop since keeps it there, and a
    /// loop nobody else is to credit for leaves the step unrestored. `nil` when the move
    /// closes none.
    func loopObjections(
        moving nodeID: String, under parentID: String, step: GuardedInverse, since sequence: UInt64
    ) -> Objection? {
        guard let chain = document.loop(moving: nodeID, under: parentID)
            ?? document.replicatedLoop(moving: nodeID, under: parentID)
        else { return nil }
        let placed = chain.compactMap { foreignWrite(to: .placement(node: $0), since: sequence) }
        guard !placed.isEmpty else { return Objection(unrestored: step.keys) }
        return Objection(kept: placed.sorted { $0.sequence < $1.sequence }.map(\.kept)).deduplicated
    }

    /// What stops a retype to a leaf of a node that holds children: whoever put them
    /// there keeps them, and one nobody else is to credit for leaves the step
    /// unrestored.
    func occupiedObjections(_ nodeID: String, step: GuardedInverse) -> Objection {
        let owners = document.childIDs(of: nodeID).compactMap { childID in
            foreignWrite(to: .placement(node: childID), since: 0) ?? foreignWrite(to: .existence(node: childID), since: 0)
        }
        guard !owners.isEmpty else { return Objection(unrestored: step.keys) }
        return Objection(kept: owners.sorted { $0.sequence < $1.sequence }.map(\.kept)).deduplicated
    }

    /// The objections to removing or rebuilding a subtree: every later write by
    /// someone else to a node inside it, and every node of theirs that the entry's own
    /// change, or a later one, brought into it (``ChangeLedger/arrivals``).
    ///
    /// A subtree an earlier step of the reversal put back is the reversal's own, so no
    /// one else can have written inside it.
    func subtreeObjections(_ rootID: String, since sequence: UInt64, scope: ReversalScope) -> Objection? {
        guard document.nodes[rootID] != nil else {
            if !scope.isMissing(rootID, in: document) {
                return nil
            }
            return objections(missing: [.existence(node: rootID)], written: [], since: sequence)
        }
        let subtree = Set(document.descendantIDs(of: rootID))
        let written = ledger.stamps.keys.filter { $0.nodeID.map(subtree.contains) ?? false }
        let arrived = ledger.arrivals.compactMap { nodeID, stamp in
            subtree.contains(nodeID) && stamp.author != author && stamp.sequence >= sequence
                ? (kept: KeptChange(key: .placement(node: nodeID), author: stamp.author), sequence: stamp.sequence)
                : nil
        }
        return objections(missing: [], written: written, arrived: arrived, since: sequence)
    }
}
