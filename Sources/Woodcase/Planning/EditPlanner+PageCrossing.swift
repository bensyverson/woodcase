//
//  EditPlanner+PageCrossing.swift
//  Woodcase
//

import Foundation

extension EditPlanner {
    /// What goes with a move of some nodes to another page.
    struct PageCrossing {
        /// The edits to make after the moves themselves: the connectors that follow, then
        /// the new place of each board that would have covered another.
        var operations: [EditOperation] = []

        /// The connectors left joining the two pages, one end moved and one not.
        var splitConnectorIDs: [String] = []

        /// Each board given a new place, as it will be.
        var placed: [(id: String, node: PenNode)] = []
    }

    /// Plans what goes with moving nodes to another page.
    ///
    /// A top-level connector whose two ends are both inside the moved nodes moves with
    /// them, since a connector never joins two pages. A moved board keeps its `x`/`y`, as
    /// in Pen, unless it would cover a board of the page it arrives on, when it goes past
    /// the rightmost one, as `add` places a root that says nowhere. A nested node that
    /// becomes a board is always placed so: its coordinates were its parent's.
    ///
    /// - Parameters:
    ///   - ids: The moved nodes, none inside another, stored.
    ///   - pageID: The page they go to.
    ///   - asBoards: Whether they become that page's top-level nodes.
    ///   - document: The document before the move.
    static func pageCrossing(
        of ids: [String], to pageID: String, asBoards: Bool, in document: EditableDocument
    ) -> PageCrossing {
        var crossing = PageCrossing()
        let moved = ids.reduce(into: Set<String>()) { $0.formUnion(document.descendantIDs(of: $1)) }
            .union(ids)
        let enclosed = connectorIDs(enclosedBy: ids, in: document).filter { id in
            document.parentID(of: id) == nil && document.pageID(containing: id) != pageID && !moved.contains(id)
        }
        crossing.operations = enclosed.map {
            .moveNode(EditOperation.MoveNode(nodeID: $0, pageID: pageID))
        }
        crossing.splitConnectorIDs = connectorIDs(attachedTo: moved, in: document).filter { !enclosed.contains($0) }
        guard asBoards else { return crossing }

        func boards(_ page: String?) -> [RootOverlap.Root] {
            RootOverlap.roots(in: document, pageID: page)
                .filter { !RootOverlap.isConnection(document.nodes[$0.id]) }
        }
        var occupied = boards(pageID).map(\.rect)
        for id in ids {
            guard var node = document.node(id: id), !RootOverlap.isConnection(node) else { continue }
            let drawn = document.parentID(of: id) == nil
                ? boards(document.pageID(containing: id)).first { $0.id == id }?.rect : nil
            if let drawn, !occupied.contains(where: { covers($0, drawn) }) {
                occupied.append(drawn)
                continue
            }
            guard !occupied.isEmpty else { continue }
            let x = (occupied.map { $0.x + $0.width }.max() ?? 0) + RootOverlap.margin
            let y = occupied.map(\.y).min() ?? 0
            node.common.x = .literal(x)
            node.common.y = .literal(y)
            crossing.placed.append((id, node))
            crossing.operations.append(.setProperties(EditOperation.SetProperties(
                nodeID: id, properties: ["common.x": number(x), "common.y": number(y)]
            )))
            occupied.append(PenRect(x: x, y: y, width: drawn?.width ?? 0, height: drawn?.height ?? 0))
        }
        return crossing
    }

    /// Whether two rects share any area.
    private static func covers(_ one: PenRect, _ other: PenRect) -> Bool {
        one.x < other.x + other.width && other.x < one.x + one.width
            && one.y < other.y + other.height && other.y < one.y + one.height
    }
}
