//
//  RevisionHintNote.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// What a write says on standard error when it let a document revision stand in for a
/// node's.
///
/// The write is right, only brittle: the document's revision fails on any foreign write
/// anywhere in the file. So it is a hint beside the answer and the exit code stays 0.
/// Standard error keeps standard output the answer, as for every other note.
enum RevisionHintNote {
    /// Says each hint, one line apiece.
    ///
    /// - Parameters:
    ///   - hints: The hints a write's result carries.
    ///   - file: The .pen file the write acted on, which the hint's commands name.
    static func say(_ hints: [RevisionHint], file: URL) {
        for hint in hints {
            StandardError.write("woodcase: hint: \(hint.message(file: file.path))")
        }
    }
}
