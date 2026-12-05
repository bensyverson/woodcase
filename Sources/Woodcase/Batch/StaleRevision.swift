//
//  StaleRevision.swift
//  Woodcase
//

import Foundation

/// The revision a refused batch line quoted, and the one the node holds now.
///
/// ``BatchLineResult/staleRevision`` carries it so a caller can look the token up (the
/// command line checks the activity log for a document revision) without parsing the
/// line's prose. The library itself never reads a log.
public struct StaleRevision: Friendly {
    /// Creates a stale revision.
    ///
    /// - Parameters:
    ///   - token: The revision the line quoted as `rev`.
    ///   - nodeRevision: The revision the node holds now.
    public init(token: String, nodeRevision: String) {
        self.token = token
        self.nodeRevision = nodeRevision
    }

    /// The revision the line quoted as `rev`.
    public var token: String

    /// The revision the node holds now.
    public var nodeRevision: String
}
