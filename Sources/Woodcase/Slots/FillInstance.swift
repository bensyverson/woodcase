//
//  FillInstance.swift
//  Woodcase
//

import Foundation

/// An instance a stored ref's overrides write — in a slot fill, or as a `descendants`
/// entry replacing a node outright or repointing a nested `ref` — which no stored node
/// holds.
///
/// It expands and breaks like any other instance, but it has no stored identity: it is
/// named by its expanded address, and an edit to it is an override on ``refID``
/// (``EditableDocument/instancesInFills(ofComponent:)``).
public struct FillInstance: Friendly {
    /// How the overrides write the instance.
    public enum Placement: String, Friendly {
        /// A node of a slot fill — the `children` of a `descendants` entry, at any depth,
        /// or of a fill an instance there writes in turn.
        case fill
        /// A `descendants` entry that replaces a node with a `type: ref`.
        case replacement
        /// A `descendants` entry that repoints a nested `ref` by writing `ref` over it.
        case repoint
    }

    /// Creates a fill instance.
    ///
    /// - Parameters:
    ///   - address: Its expanded address.
    ///   - refID: The stored ref whose overrides write it.
    ///   - placement: How they write it.
    public init(address: String, refID: String, placement: Placement) {
        self.address = address
        self.refID = refID
        self.placement = placement
    }

    /// The expanded address — the stored ref, each instance stepped into, then the
    /// instance's own id (`Card1/Btn2`, `Card1/Tag/Btn3`, `Row1/Pin`) — the instance
    /// path `tree --expand` prints and ``EditableDocument/resolve(_:tags:)-(String,_)``
    /// reads.
    public var address: String

    /// The stored ref whose `descendants` write it, which an edit to it overrides.
    public var refID: String

    /// How the overrides write it.
    public var placement: Placement
}
