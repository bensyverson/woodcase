//
//  ComponentDisposition.swift
//  Woodcase
//

import Foundation

/// What a delete does about components it removes that are still used elsewhere: the
/// three choices an editor offers before it deletes a page or a board.
public enum ComponentDisposition: String, Friendly, CaseIterable {
    /// Delete nothing: the delete is refused, naming the instances.
    case refuse

    /// Turn each instance elsewhere into an independent copy, then delete.
    case detach

    /// Move each component still used elsewhere to the top level of the first page left,
    /// with any component it uses that the delete would otherwise remove, then delete.
    case move
}
