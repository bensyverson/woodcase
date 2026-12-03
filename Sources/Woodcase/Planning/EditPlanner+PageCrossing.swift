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

        /// The connectors the move leaves joining two pages.
        var splitConnectorIDs: [String] = []

        /// Each board given a new place, as it will be.
        var placed: [(id: String, node: PenNode)] = []
    }

    /// Plans what goes with moving nodes to another page.
    ///
    /// A top-level connector whose two ends will both be on the target page goes there,
    /// since a connector never joins two pages; one the move leaves, or takes, away from
    /// an end is reported as split. A moved board keeps its `x`/`y`, as
    /// in Pen, unless it would cover a board of the page it arrives on, when it goes past
    /// the rightmost one, as `add` places a root that says nowhere. A nested node that
    /// becomes a board is always placed so: its coordinates were its parent's.
    ///
    /// - Parameters:
    ///   - ids: The moved nodes, none inside another, stored.
    ///   - pageID: The page they go to.
    ///   - asBoards: Whether they become that page's top-level nodes.
    ///   - document: The document before the move.
    ///   - measured: The drawn size of each moved node that is no board yet, so that
    ///     several of them are placed apart; one missing counts as a point.
    static func pageCrossing(
        of ids: [String], to pageID: String, asBoards: Bool, in document: EditableDocument,
        measured: [String: PenSize] = [:]
    ) -> PageCrossing {
        var crossing = PageCrossing()
        let moved = ids.reduce(into: Set<String>()) { $0.formUnion(document.descendantIDs(of: $1)) }
            .union(ids)
        for id in moved.sorted() {
            // A connector that moves itself arrives on the page, whatever its ends do.
            guard let ends = endPages(ofConnector: id, moving: moved, to: pageID, in: document),
                  ends.contains(where: { $0 != nil && $0 != pageID })
            else { continue }
            crossing.splitConnectorIDs.append(id)
        }
        for id in connectorIDs(attachedTo: moved, in: document) {
            guard let ends = endPages(ofConnector: id, moving: moved, to: pageID, in: document) else { continue }
            let current = document.pageID(containing: id)
            if ends.allSatisfy({ $0 == pageID }) {
                if current == pageID {
                    continue
                }
                if document.parentID(of: id) == nil {
                    crossing.operations.append(.moveNode(EditOperation.MoveNode(nodeID: id, pageID: pageID)))
                    continue
                }
            } else if ends.allSatisfy({ $0 == current }) {
                continue
            }
            crossing.splitConnectorIDs.append(id)
        }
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
            let width = drawn?.width ?? measured[id]?.width ?? 0
            let height = drawn?.height ?? measured[id]?.height ?? 0
            // On an empty page the node stays where it says it is.
            guard !occupied.isEmpty else {
                occupied.append(PenRect(
                    x: node.common.x?.literalValue ?? 0, y: node.common.y?.literalValue ?? 0,
                    width: width, height: height
                ))
                continue
            }
            let x = (occupied.map { $0.x + $0.width }.max() ?? 0) + RootOverlap.margin
            let y = occupied.map(\.y).min() ?? 0
            node.common.x = .literal(x)
            node.common.y = .literal(y)
            crossing.placed.append((id, node))
            crossing.operations.append(.setProperties(EditOperation.SetProperties(
                nodeID: id, properties: ["common.x": number(x), "common.y": number(y)]
            )))
            occupied.append(PenRect(x: x, y: y, width: width, height: height))
        }
        return crossing
    }

    /// The pages a connector's two ends will be on once some nodes have moved to a page,
    /// or `nil` for a node that is no connector.
    ///
    /// An end is drawn by the stored node its path starts with: a path into an instance
    /// stays with the instance, wherever the component goes.
    private static func endPages(
        ofConnector id: String, moving moved: Set<String>, to pageID: String, in document: EditableDocument
    ) -> [String?]? {
        guard case let .connection(data) = document.node(id: id)?.kind else { return nil }
        return [data.source.path, data.target.path].map { path in
            let first = String(path.prefix { $0 != NodeAddress.separator })
            return moved.contains(first) ? pageID : document.pageID(containing: first)
        }
    }

    /// The connectors that follow some nodes moved into a stored parent on another page,
    /// as the edits to make after the moves: a planned move of one node or of a run.
    ///
    /// - Parameters:
    ///   - ids: The moved nodes, stored, none inside another.
    ///   - parentID: Their new parent, or `nil` for the canvas, where each keeps its page.
    ///   - document: The document before the move.
    static func connectorFollowing(
        of ids: [String], into parentID: String?, in document: EditableDocument
    ) -> [EditOperation] {
        guard let page = parentID.flatMap(document.pageID(containing:)) else { return [] }
        let crossing = ids.filter { document.pageID(containing: $0) != page }
        guard !crossing.isEmpty else { return [] }
        return pageCrossing(of: crossing, to: page, asBoards: false, in: document).operations
    }

    /// Whether two rects share any area.
    private static func covers(_ one: PenRect, _ other: PenRect) -> Bool {
        one.x < other.x + other.width && other.x < one.x + one.width
            && one.y < other.y + other.height && other.y < one.y + one.height
    }
}
