//
//  CRDTSnapshot+Validation.swift
//  Woodcase
//

import Foundation

public extension CRDTSnapshot {
    /// Checks a snapshot another peer sent before a replica adopts it.
    ///
    /// A replica adopting a snapshot witnesses its clock and keeps ticking its vector
    /// clock, so every time in either must be at most ``LamportClock/ceiling``; the
    /// tree's cycle check walks parent chains, so the tree must have none; and a page
    /// record holds only what a page operation may write.
    /// ``CRDTDocument/init(from:peerID:)`` runs this first.
    ///
    /// - Throws: ``RemoteInputError/snapshotTimeOutOfRange(time:)``,
    ///   ``RemoteInputError/snapshotTreeCycle(nodeID:)``,
    ///   ``RemoteInputError/invalidPageID(_:)`` or
    ///   ``RemoteInputError/reservedPageExtras(pageID:key:)``.
    func validate() throws(RemoteInputError) {
        let clockTimes = [operationLog.clock.time] + operationLog.vectorClock.entries.values.sorted()
        if let time = clockTimes.first(where: { $0 > LamportClock.ceiling }) {
            throw .snapshotTimeOutOfRange(time: time)
        }
        if let nodeID = treeMove.firstCycleNode() {
            throw .snapshotTreeCycle(nodeID: nodeID)
        }
        // Sorted, so the refusal a caller sees does not depend on dictionary order.
        for (pageID, record) in pageRecords.sorted(by: { $0.key < $1.key }) {
            try CRDTDocument.validatePageHeader(of: pageID, extras: record.extras.value)
        }
    }
}
