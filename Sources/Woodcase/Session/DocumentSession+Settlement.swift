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
        pending.arrivals.formUnion(boardsBrought(by: settlement))
    }

    /// The boards a settlement brought to a page they were not on.
    ///
    /// - Parameter settlement: What the settlement wrote, as it was.
    /// - Returns: The boards' ids.
    func boardsBrought(by settlement: FlatStoreJournal) -> [String] {
        guard let before = settlement.pages else { return [] }
        let held = EditableDocument.rootIndex(of: before)
        return document.rootPages.compactMap { nodeID, pageID in
            held[nodeID].map { $0 != pageID } == true ? nodeID : nil
        }
    }
}
