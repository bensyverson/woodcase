//
//  InstanceReport.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// The `--json` shape of `woodcase get <definition> --instances`: the component, and
/// every `ref` that draws it — stored, or written by a stored ref's overrides.
///
/// The definition and its instances are described by the same three fields, because
/// the question a caller asks next is the same for both: address it, and write to it
/// quoting its revision. Every ``Row/rev`` is
/// ``Woodcase/EditableDocument/revision(of:)`` for that node, so an agent that reads
/// the list and then overrides one instance already holds the pin that write needs —
/// and the definition's own `rev` moves whenever any instance's rendering does.
///
/// This is the one struct both the producer and any consumer decode, so the wire shape
/// cannot drift. ``Woodcase/NodeReport`` is its sibling for a plain `woodcase get`.
struct InstanceReport: Friendly {
    /// Where a row's node is written.
    enum Placement: String, Friendly {
        /// A stored node — the definition, or a `ref` the file holds.
        case stored
        /// A `ref` inside a slot fill a stored ref writes, which has no storage of its
        /// own: a write to it is an override on that ref.
        case fill
        /// A stored ref's `descendants` entry replacing a node with a `ref`: a write to
        /// it is an override on that ref, as for a fill.
        case replacement
        /// A stored ref's `descendants` entry repointing a nested `ref` at the
        /// component: a write to it is an override on that ref, as for a fill.
        case repoint
    }

    /// One node in the listing: the definition, or one instance of it.
    struct Row: Friendly {
        /// Creates a row.
        ///
        /// - Parameters:
        ///   - id: The node's id, or a written instance's expanded address.
        ///   - address: The node's full name path.
        ///   - rev: The revision a write against it quotes.
        ///   - placement: Where it is written.
        init(id: String, address: String, rev: String, placement: Placement = .stored) {
            self.id = id
            self.address = address
            self.rev = rev
            self.placement = placement
        }

        /// The node's id — the address every verb accepts, whatever it is named. For an
        /// instance a fill or replacement writes, which has no id of its own, its
        /// expanded address (`Hld01/Fil01`).
        let id: String

        /// The node's full name path, which resolves back to this same node.
        let address: String

        /// The revision a write against this node must quote back — for a written
        /// instance, the revision of the stored ref its override lands on.
        let rev: String

        /// Where the node is written, which says what a write to it becomes.
        let placement: Placement
    }

    /// Creates a report.
    ///
    /// - Parameters:
    ///   - definition: The reusable component the instances point at.
    ///   - instances: Every `ref` targeting it, in document order, each written one
    ///     where the stored ref that writes it sits.
    init(documentRevision: String, definition: Row, instances: [Row]) {
        self.documentRevision = documentRevision
        self.definition = definition
        self.instances = instances
    }

    /// The document revision the report was read at.
    let documentRevision: String

    /// The reusable component the listing is about.
    let definition: Row

    /// Every `ref` whose target is that component, in document order — each one a fill
    /// or replacement writes where the stored ref that writes it sits. Empty when
    /// nothing points at it — which is an answer, not a failure.
    let instances: [Row]
}
