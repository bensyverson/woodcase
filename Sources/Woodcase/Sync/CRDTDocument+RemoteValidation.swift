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
    /// Refuses a page operation that is wrong in any state: the id of the page list,
    /// which a node may not take either, or extras that would be written over the page's
    /// own keys. Any other id a file may hold is taken. What depends on the state it
    /// finds is taken, logged and settled.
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
        case let .createNode(p) where p.node.id == Self.rootListID:
            pageID = p.node.id
        default:
            return
        }
        try Self.validatePageHeader(of: pageID, extras: extras)
    }

    /// Refuses a page id or extras no replica may hold.
    ///
    /// - Parameters:
    ///   - pageID: The page.
    ///   - extras: Its unmodeled keys, where given.
    /// - Throws: ``RemoteInputError/invalidPageID(_:)`` or
    ///   ``RemoteInputError/reservedPageExtras(pageID:key:)``.
    static func validatePageHeader(of pageID: String, extras: PenExtras?) throws(RemoteInputError) {
        guard pageID != rootListID else { throw .invalidPageID(pageID) }
        if let key = extras.flatMap(PenPage.ownKey(in:)) {
            throw .reservedPageExtras(pageID: pageID, key: key)
        }
    }
}
