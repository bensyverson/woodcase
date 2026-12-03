//
//  EditableDocument+AllOrNothing.swift
//  Woodcase
//

import Foundation

/// Edits carried out as several primitives — a detach, a detaching delete, a
/// collaborative replace, a session's change of several operations — land whole or not
/// at all.
extension EditableDocument {
    /// Runs an edit made of several primitives, putting the document back as it was if
    /// one of them throws.
    ///
    /// The CRDT goes back with the flat store: its operations were never returned to the
    /// caller, so no peer holds them, and keeping them would leave this replica apart
    /// from every other.
    ///
    /// - Parameter body: The edit.
    /// - Returns: Whatever `body` returns.
    /// - Throws: Whatever `body` throws, the document unchanged (``restore(_:)``).
    func allOrNothing<T>(_ body: () throws -> T) throws -> T {
        let before = savepoint()
        do {
            return try body()
        } catch {
            restore(before)
            throw error
        }
    }
}
