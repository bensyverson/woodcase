//
//  EditPlanner+MoveRun.swift
//  Woodcase
//

import Foundation

extension EditPlanner {
    /// Plans moving a run of stored nodes to a stored parent, as one edit: the nodes land
    /// side by side in the order given, at `index` counted among the parent's children
    /// with the moving nodes taken out (``RunLanding``), each keeping its drawn size and,
    /// given `offset`, its drawn place, as a single move does.
    ///
    /// Each move is checked against the document as it stands without its index, which
    /// is right only once the moves before it have landed; the run's index is checked
    /// against the children left once the run is out.
    ///
    /// - Parameters:
    ///   - ids: The nodes, stored, top-most only.
    ///   - parentID: The new parent's stored id, or `nil` for the canvas.
    ///   - index: Where the first node goes, counted without the moving nodes; `nil`
    ///     puts the run last.
    ///   - offset: How far the nodes are carried on the canvas, or `nil`.
    ///   - snapping: How each new `x`/`y` is rounded.
    ///   - document: The document, as it stands.
    ///   - layout: The layout of `document` as it stands.
    /// - Returns: Each node's move, then any size and place it keeps, then the connectors
    ///   that follow the run to another page.
    /// - Throws: ``EditRefusal`` naming why nothing should be written.
    static func planStoredRun(
        _ ids: [String],
        into parentID: String?,
        at index: Int?,
        keepingDrawnPlace offset: PenPoint?,
        snapping: PlacementSnapping,
        in document: EditableDocument,
        layout: PenLayoutState
    ) throws(EditRefusal) -> [EditOperation] {
        var landings = try runLandings(
            at: index, in: parentID, pageIDs: ids.compactMap(document.pageID(containing:)), moving: ids,
            address: ids.first ?? "", of: document
        )
        var operations: [EditOperation] = []
        for id in ids {
            let page = parentID == nil ? document.pageID(containing: id) : nil
            operations += try planRunStep(
                id, into: parentID, at: landings.land(id, onPage: page), keepingDrawnPlace: offset,
                snapping: snapping, in: document, layout: layout
            )
        }
        // Asked of the whole run: a connector may join two of the nodes moving.
        return operations + connectorFollowing(of: ids, into: parentID, in: document)
    }

    /// Plans one stored node's move in a run, at the index its ``RunLanding`` gave it:
    /// checked against the document as it stands without that index, which is right only
    /// once the run's edits before it have landed.
    ///
    /// - Parameters:
    ///   - id: The node, stored.
    ///   - parentID: The new parent's stored id, or `nil` for the canvas.
    ///   - index: The index its landing gave it, or `nil` to put it last.
    ///   - offset: How far the node is carried on the canvas, or `nil`.
    ///   - snapping: How its new `x`/`y` are rounded.
    ///   - document: The document, as it stands.
    ///   - layout: The layout of `document` as it stands.
    /// - Returns: The move, then any size and place it keeps.
    /// - Throws: ``EditRefusal`` naming why nothing should be written.
    static func planRunStep(
        _ id: String,
        into parentID: String?,
        at index: Int?,
        keepingDrawnPlace offset: PenPoint?,
        snapping: PlacementSnapping,
        in document: EditableDocument,
        layout: PenLayoutState
    ) throws(EditRefusal) -> [EditOperation] {
        try validateMove(id, into: parentID, at: nil, address: id, in: document)
        return storedMoveOperations(
            id, into: parentID, at: index, keepingDrawnPlace: offset, snapping: snapping, in: document, layout: layout
        )
    }

    /// The landing of a run in a stored parent or on the canvas, or the refusal of an
    /// index past the children left once the run is out.
    ///
    /// - Parameters:
    ///   - index: Where the run's first node goes, counted without the moving nodes.
    ///   - parentID: The new parent's stored id, or `nil` for the canvas.
    ///   - pageIDs: On the canvas, the pages the run lands on.
    ///   - ids: The stored nodes moving; any not among the parent's children are ignored.
    ///   - address: What a refusal names.
    ///   - document: The document, as it stands.
    static func runLandings(
        at index: Int?, in parentID: String?, pageIDs: [String], moving ids: [String], address: String,
        of document: EditableDocument
    ) throws(EditRefusal) -> RunLandings {
        do {
            return try RunLandings(index: index, in: parentID, pageIDs: pageIDs, moving: ids, of: document)
        } catch {
            throw EditRefusal(error, address: address, in: document)
        }
    }
}
