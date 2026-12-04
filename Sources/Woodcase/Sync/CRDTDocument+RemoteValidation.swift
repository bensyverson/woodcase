//
//  CRDTDocument+RemoteValidation.swift
//  Woodcase
//

import Foundation

public extension CRDTDocument {
    /// Checks a remote operation against the boundary's bounds without changing anything.
    ///
    /// ``processRemote(operation:document:)`` runs this first and drops an operation it
    /// refuses, so a refused operation is never logged, witnessed or applied. The
    /// operation's own time and every dependency entry must be admitted by
    /// ``LamportClock/admits(_:after:)`` against the local Lamport time. Every other
    /// remote value — ids, property paths, values, list positions — is safe to apply as
    /// given: an unknown id or path, or a value that does not decode, is a no-op.
    ///
    /// - Parameter operation: The operation a peer sent.
    /// - Throws: ``RemoteInputError/timeOutOfRange(operation:localTime:)`` or
    ///   ``RemoteInputError/dependencyOutOfRange(operation:peer:time:localTime:)``.
    func validateRemote(_ operation: CRDTOperation) throws(RemoteInputError) {
        let localTime = operationLog.clock.time
        guard LamportClock.admits(operation.id.time, after: localTime) else {
            throw .timeOutOfRange(operation: operation.id, localTime: localTime)
        }
        // Sorted, so the refusal a caller sees does not depend on dictionary order.
        for (peer, time) in operation.dependencies.entries.sorted(by: { $0.key < $1.key })
            where !LamportClock.admits(time, after: localTime)
        {
            throw .dependencyOutOfRange(operation: operation.id, peer: peer, time: time, localTime: localTime)
        }
        try validatePage(operation.payload)
    }
}

extension CRDTDocument {
    /// The keys a page object holds as its own, which extras may not.
    private static let pageKeys = ["children", "id", "name", "type"]

    /// Refuses a page operation that is wrong in any state: an id no page can have, or
    /// extras that would be written over the page's own keys. What depends on the state
    /// it finds is taken, logged and settled.
    private func validatePage(_ payload: CRDTOperation.Payload) throws(RemoteInputError) {
        let pageID: String
        var extras: PenExtras?
        switch payload {
        case let .createPage(p):
            (pageID, extras) = (p.pageID, p.extras)
        case let .deletePage(p):
            pageID = p.pageID
        case let .setPageProperty(p):
            pageID = p.pageID
            if case let .extras(written) = p.write {
                extras = written
            }
        default:
            return
        }
        guard PenID.isValid(pageID), pageID != Self.rootListID else { throw .invalidPageID(pageID) }
        if let key = Self.pageKeys.first(where: { extras?[$0] != nil }) {
            throw .reservedPageExtras(pageID: pageID, key: key)
        }
    }
}
