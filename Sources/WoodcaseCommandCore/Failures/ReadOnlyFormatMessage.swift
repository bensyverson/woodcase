//
//  ReadOnlyFormatMessage.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// The sentence a write verb prints when the document may only be read: it declares a
/// version this build may not write, or it has more than one page.
///
/// ``PenFormatWriteRefusal`` says which file, why, and that the file is read-only.
/// Standing at a shell, the next step is to know that reading still works and what it
/// would take to write:
///
/// ```
/// Cannot write /w/design.pen: it declares .pen format 2.27, a newer minor version
/// than the 2.26 this build models, so it is read-only — the read verbs (`woodcase tree`,
/// `get`, `lint`, `render`, `shot`) still work; to edit it, update Woodcase to a build
/// that writes 2.27, or edit it in Pen.
/// ```
///
/// Every write verb prints this one, and so does `woodcase migrate` for each file it
/// refuses.
enum ReadOnlyFormatMessage {
    /// The whole sentence: the refusal, then what still works and what to do.
    ///
    /// - Parameter refusal: The refused write.
    /// - Returns: One line for standard error.
    static func describe(_ refusal: PenFormatWriteRefusal) -> String {
        switch refusal.reason {
        case let .formatVersion(declared):
            "\(refusal) — the read verbs (`woodcase tree`, `get`, `lint`, `render`, `shot`) still work; "
                + "to edit it, update Woodcase to a build that writes \(needed(for: declared)), or edit it in Pen."
        case .multiplePages:
            "\(refusal) — the read verbs (`woodcase tree`, `get`, `lint`, `render`, `shot`) still work "
                + "on its first page; to edit it, use Pen."
        }
    }

    /// What a build would have to write: the minor itself, or the whole of another major.
    private static func needed(for declared: PenFormatVersion) -> String {
        declared.relation() == .newerMinor ? declared.description : "\(declared.major).x"
    }
}
