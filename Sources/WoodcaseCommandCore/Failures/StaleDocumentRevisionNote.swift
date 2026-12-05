//
//  StaleDocumentRevisionNote.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// The sentence a stale `--rev` or bare `--guard` earns when the token was never a node's.
///
/// The `tree` header prints the *document's* revision, and a caller who quotes it where a
/// node's belongs is refused as soon as anything in the file moves. "The node has changed"
/// then sends them looking for an edit that never touched their node, so the refusal says
/// what the token was. The activity log is the record of every revision the document has
/// had, so a token it holds as one is named for what it is; any other stale token gets the
/// plain conflict.
enum StaleDocumentRevisionNote {
    /// The sentence to append to a conflict's message, if its token was a document revision.
    ///
    /// - Parameters:
    ///   - error: What the write was refused with.
    ///   - file: The .pen file the write acted on, whose log is read. Reading it costs
    ///     nothing on a write that works: this runs only once one has been refused.
    /// - Returns: The sentence, or `nil` when `error` is not a node-scoped stale token or
    ///   the log does not hold the token as a document revision.
    static func sentence(for error: any Error, editing file: URL?) -> String? {
        guard let conflict = Conflict(error) else { return nil }
        return sentence(for: conflict, editing: file)
    }

    /// The sentence to append to a refused batch line, if its token was a document revision.
    ///
    /// - Parameters:
    ///   - stale: The token the line quoted and the node's revision now.
    ///   - file: The .pen file the batch acted on, whose log is read.
    /// - Returns: The sentence, or `nil` when the log does not hold the token as a
    ///   document revision.
    static func sentence(for stale: StaleRevision, editing file: URL?) -> String? {
        sentence(for: Conflict(token: stale.token, nodeRevision: stale.nodeRevision), editing: file)
    }

    private static func sentence(for conflict: Conflict, editing file: URL?) -> String? {
        guard let file, isDocumentRevision(conflict.token, of: file) else { return nil }
        return """
        \(conflict.token) is the document's revision, not the node's, so it moves under any \
        write in the file. Quote the node's rev instead, \(conflict.nodeRevision) now, from \
        `woodcase get \(file.path) <node>` or `woodcase tree \(file.path) --json`.
        """
    }

    /// The token and the node revision a refusal names.
    private struct Conflict {
        /// The revision the caller quoted.
        var token: String
        /// The node's revision now.
        var nodeRevision: String

        init(token: String, nodeRevision: String) {
            self.token = token
            self.nodeRevision = nodeRevision
        }

        init?(_ error: any Error) {
            switch error {
            case let EditingError.revisionConflict(_, expected, actual):
                (token, nodeRevision) = (expected, actual)
            case let BatchError.guardConflict(_, address, expected, actual, _) where address != nil:
                // An address-less conflict is a document-scoped pin, which means what it says.
                (token, nodeRevision) = (expected, actual)
            default:
                return nil
            }
        }
    }

    /// Whether the activity log holds `token` as a revision the file has had.
    private static func isDocumentRevision(_ token: String, of file: URL) -> Bool {
        let log = ActivityLogLocation.log(for: file)
        guard let page = try? ActivityReader(log: log).read(file: file) else { return false }
        return page.events.contains { $0.revision == token || $0.parent == token }
    }
}
