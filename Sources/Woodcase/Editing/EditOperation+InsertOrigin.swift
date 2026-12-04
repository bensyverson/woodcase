//
//  EditOperation+InsertOrigin.swift
//  Woodcase
//

import Foundation

public extension EditOperation.InsertNode {
    /// Where the values of an inserted subtree come from.
    ///
    /// The guards against values an author must not write (``VariantWriteRefusal``, and
    /// the `reusable` Pen drops from a note or a browser) judge what a writer types. A
    /// file may already hold such a value — a `ref` still asking a value its set has since
    /// lost — and copying or detaching it types nothing new. Every other guard, the
    /// component-loop rule included, applies whatever the origin.
    enum Origin: Friendly {
        /// The writer composed the subtree: every value in it is judged.
        case authored

        /// The subtree is a copy of nodes a file already holds, as `cp`, Duplicate, a
        /// paste and a detach insert. Its values pass as they are, except an axis value on
        /// the subtree's own root that the place it lands does not already hold: that
        /// value is read against another set, or none.
        ///
        /// What the writer then changes on the copy is a later edit, judged as any other.
        case carried
    }
}
