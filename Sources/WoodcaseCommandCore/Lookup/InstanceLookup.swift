//
//  InstanceLookup.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// Answers "who instances this component?" — the read side of the guard `rm` and
/// `replace` already enforce, so it lists every instance a delete would detach or
/// refuse for.
///
/// ``Woodcase/EditableDocument/instanceIDs(ofComponent:)`` and
/// ``Woodcase/EditableDocument/instancesInFills(ofComponent:)`` are the library's answer
/// and this adds nothing to them but order: the stored ids come back in document order
/// rather than by name path, each instance a stored ref's overrides write — in a slot
/// fill, or as a replacement — where that ref sits, so the listing reads top-down like
/// `tree` and like the file. `get --instances` is a thin shell around this, the way
/// `get` is around ``NodeLookup``.
enum InstanceLookup {
    /// Every `ref` that draws the component an address names.
    ///
    /// - Parameters:
    ///   - address: The definition, in any form
    ///     ``Woodcase/EditableDocument/resolve(_:tags:)-(String,_)`` accepts.
    ///   - document: The document to read.
    /// - Returns: The definition and its instances, in document order, each written one
    ///   where the stored ref that writes it sits.
    /// - Throws: ``CommandFailure`` with ``ExitCode/usage`` when the address names a
    ///   node that is not a reusable component — nothing can instance it, so an empty
    ///   list would be a plausible wrong answer; and whatever
    ///   ``Woodcase/EditableDocument/resolve(_:tags:)-(String,_)`` throws for an
    ///   address that names no single node.
    static func find(_ address: String, in document: EditableDocument) throws -> InstanceReport {
        let resolved = try document.resolve(address)
        guard case let .node(id) = resolved, document.componentRegistry[id] != nil else {
            throw notAComponent(address, resolved: resolved, in: document)
        }
        guard let revision = document.revision(of: id) else {
            throw EditingError.nodeNotFound(id: id)
        }

        let instances = Set(document.instanceIDs(ofComponent: id))
        let written = Dictionary(grouping: document.instancesInFills(ofComponent: id), by: \.refID)
        let rows = document.nodeIDsInDocumentOrder().flatMap { nodeID in
            (instances.contains(nodeID) ? [row(id: nodeID, in: document)].compactMap(\.self) : [])
                + (written[nodeID] ?? []).compactMap { row(for: $0, in: document) }
        }

        return InstanceReport(
            documentRevision: document.documentRevision,
            definition: InstanceReport.Row(id: id, address: document.namePath(of: id), rev: revision),
            instances: rows
        )
    }

    // MARK: - Rows

    /// One instance as a row, or `nil` for an id the document no longer holds.
    private static func row(id: String, in document: EditableDocument) -> InstanceReport.Row? {
        guard let revision = document.revision(of: id) else { return nil }
        return InstanceReport.Row(id: id, address: document.namePath(of: id), rev: revision)
    }

    /// One instance a stored ref's overrides write as a row: its expanded address for an
    /// id, and the revision of the ref an override to it lands on.
    private static func row(for instance: FillInstance, in document: EditableDocument) -> InstanceReport.Row? {
        guard let revision = document.revision(of: instance.refID) else { return nil }
        // The address names the instance's path through the ref; a replacement's is the
        // key it replaces, which the resolver does not reach, so its name path is read
        // from the key.
        let resolved = (try? document.resolve(instance.address)) ?? .instanceDescendant(
            refID: instance.refID,
            descendantKey: String(instance.address.dropFirst(instance.refID.count + 1))
        )
        let placement: InstanceReport.Placement = switch instance.placement {
        case .fill: .fill
        case .replacement: .replacement
        case .repoint: .repoint
        }
        return InstanceReport.Row(
            id: instance.address,
            address: document.namePath(of: resolved),
            rev: revision,
            placement: placement
        )
    }

    // MARK: - Refusals

    /// The refusal for an address that names something no `ref` can point at.
    ///
    /// A node inside a component instance is included: it has no stored identity of
    /// its own, so it cannot be a component either. Both name `tree` as the next
    /// command, because "what is in here" is the question the caller most likely meant.
    private static func notAComponent(
        _ address: String,
        resolved: ResolvedNodeAddress,
        in document: EditableDocument
    ) -> CommandFailure {
        let path = document.namePath(of: resolved)
        return CommandFailure(
            message: "\(path) is not a reusable component, so no `ref` can instance it. Only a "
                + "node with `common.reusable=true` has instances — `woodcase tree <file>` marks "
                + "each of those with a `*`. Run `woodcase tree <file> \(address)` to see what "
                + "this one holds.",
            exitCode: .usage
        )
    }
}
