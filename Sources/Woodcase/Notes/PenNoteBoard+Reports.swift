//
//  PenNoteBoard+Reports.swift
//  Woodcase
//

import Foundation

public extension PenNoteBoard {
    /// What `woodcase notes --json` prints.
    struct NotesReport: Friendly {
        /// The document's revision the notes were read at.
        public var documentRevision: String
        /// The notes, in document order.
        public var notes: [Note]

        /// Creates a report.
        ///
        /// - Parameters:
        ///   - documentRevision: The document's revision.
        ///   - notes: The notes.
        public init(documentRevision: String, notes: [Note]) {
            self.documentRevision = documentRevision
            self.notes = notes
        }
    }

    /// What `woodcase comments --json` prints.
    struct CommentsReport: Friendly {
        /// The document's revision the threads were read at.
        public var documentRevision: String
        /// The threads, in the document order of their first messages.
        public var threads: [PenCommentThread]

        /// Creates a report.
        ///
        /// - Parameters:
        ///   - documentRevision: The document's revision.
        ///   - threads: The threads.
        public init(documentRevision: String, threads: [PenCommentThread]) {
            self.documentRevision = documentRevision
            self.threads = threads
        }
    }
}
