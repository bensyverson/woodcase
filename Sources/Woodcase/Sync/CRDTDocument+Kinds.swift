//
//  CRDTDocument+Kinds.swift
//  Woodcase
//

import Foundation

/// What an id names, as replica state: one last-writer-wins register per id, written by
/// every create.
///
/// Pages and nodes share one id namespace, and an id can be reused across the two — a
/// file merge deletes a page and gives its id to a node, and undo puts it back. The
/// newest create decides which it is, whatever order the creates arrive in, so an id is a
/// page or a node and never both. A payload written for the other kind is ignored, or,
/// for a node's property, kept dormant for a create that makes the id a node again.
extension CRDTDocument {
    /// The two things an id can name.
    public enum ElementKind: String, Friendly {
        /// A node.
        case node
        /// A page.
        case page
    }

    /// Whether an id names a page, live or deleted.
    ///
    /// - Parameter id: The id.
    /// - Returns: `false` for a node and for an id nothing created.
    func isPage(_ id: String) -> Bool {
        kinds[id]?.value == .page
    }

    /// Writes an id's kind register, keeping the newer write.
    ///
    /// - Parameters:
    ///   - kind: What the creating operation makes the id.
    ///   - id: The id.
    ///   - timestamp: The create's timestamp.
    func recordKind(_ kind: ElementKind, of id: String, at timestamp: Timestamp) {
        if kinds[id] == nil {
            kinds[id] = LWWRegister(value: kind, timestamp: timestamp)
        } else {
            kinds[id]?.set(kind, at: timestamp)
        }
    }
}
