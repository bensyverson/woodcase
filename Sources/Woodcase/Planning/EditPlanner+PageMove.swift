//
//  EditPlanner+PageMove.swift
//  Woodcase
//

import Foundation

public extension EditPlanner {
    /// Plans moving nodes to the top level of a page, as boards there.
    ///
    /// A board keeps its `x`/`y`, as in Pen, unless it would cover a board of the page it
    /// arrives on, when it goes past the rightmost one; a node lifted from inside another
    /// is placed the same way, apart from the rest by its drawn size, and keeps a fill
    /// size it was drawn at. A connector both of whose ends arrive goes with them. The
    /// lock rule is a move's: a locked board, or one inside a locked node, stays; a board
    /// holding a locked node moves.
    ///
    /// - Parameters:
    ///   - nodeIDs: The stored nodes.
    ///   - pageID: The page they go to; a node already there is reordered.
    ///   - index: Where the first goes among that page's boards, counted without the
    ///     moving nodes; `nil` puts them last.
    ///   - document: The document, as it stands.
    ///   - layout: The layout of `document` as it stands.
    /// - Returns: The plan.
    /// - Throws: ``EditRefusal`` naming why nothing should be written.
    static func planMove(
        nodeIDs: [String], toPage pageID: String, at index: Int? = nil, in document: EditableDocument,
        layout: PenLayoutState
    ) throws(EditRefusal) -> PageMovePlan {
        try planMove(nodeIDs: nodeIDs, toPage: pageID, at: index, in: document) { layout }
    }
}

extension EditPlanner {
    /// ``planMove(nodeIDs:toPage:at:in:layout:)``, laying the document out only for a
    /// move that measures: of a node with a fill size, or one lifted from inside another.
    static func planMove(
        nodeIDs: [String], toPage pageID: String, at index: Int?, in document: EditableDocument,
        measuring layout: () -> PenLayoutState
    ) throws(EditRefusal) -> PageMovePlan {
        var laidOut: PenLayoutState?
        func measured() -> PenLayoutState {
            let state = laidOut ?? layout()
            laidOut = state
            return state
        }
        return try lockChecked(in: document, operations: \.operations) { () throws(EditRefusal) -> PageMovePlan in
            _ = try requiredPage(pageID, in: document)
            var stored: [String] = []
            for id in nodeIDs {
                let node = try restructuredID(id, in: document)
                if !stored.contains(node) {
                    stored.append(node)
                }
            }
            let asked = Set(stored)
            let ids = stored.filter { !document.ancestors(of: $0).contains(where: asked.contains) }
            var landing = try runLandings(
                at: index, in: nil, pageIDs: [pageID], moving: ids, address: ids.first ?? pageID, of: document
            )
            var operations: [EditOperation] = []
            for id in ids {
                operations.append(.moveNode(EditOperation.MoveNode(
                    nodeID: id, newParentID: nil, index: landing.land(id, onPage: pageID), pageID: pageID
                )))
                operations += keptSizes(movingNode: id, into: nil, in: document) { measured() }
            }
            let arriving = ids.filter { document.pageID(containing: $0) != pageID || document.parentID(of: $0) != nil }
            let crossing = pageCrossing(
                of: arriving, to: pageID, asBoards: true, in: document,
                measured: arriving.contains { document.parentID(of: $0) != nil }
                    ? drawnSizes(of: arriving, in: document, layout: measured()) : [:]
            )
            return PageMovePlan(
                operations: operations + crossing.operations,
                placed: crossing.placed.map(\.node),
                splitConnectorIDs: crossing.splitConnectorIDs
            )
        }
    }
}

extension EditPlanner {
    /// The drawn size of each stored node the layout drew.
    static func drawnSizes(
        of ids: [String], in document: EditableDocument, layout: PenLayoutState
    ) -> [String: PenSize] {
        ids.reduce(into: [:]) { sizes, id in
            sizes[id] = layout.rects[document.expandedID(of: .node(id: id))]?.drawnSize
        }
    }
}
