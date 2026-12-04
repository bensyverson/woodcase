//
//  DocumentSession+Settlement.swift
//  Woodcase
//

import Foundation

extension DocumentSession {
    /// Adds to a change what settling an operation against the CRDT wrote beyond it: its
    /// invalidation, and the nodes it brought under a parent.
    ///
    /// - Parameters:
    ///   - settlement: What the settlement wrote, as it was.
    ///   - pending: The change.
    func noteSettlement(_ settlement: FlatStoreJournal, into pending: inout PendingChange) {
        guard !settlement.movesNothing(in: document) else { return }
        var probe = ChangeInvalidation.RemoteProbe(document)
        probe.journal = settlement
        pending.invalidation.formUnion(probe.invalidation(of: [], after: document))
        for (nodeID, before) in settlement.parents {
            if let parentID = document.parents[nodeID], parentID != before {
                pending.arrivals.insert(nodeID)
            }
        }
    }
}
