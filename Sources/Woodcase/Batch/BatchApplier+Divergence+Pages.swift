//
//  BatchApplier+Divergence+Pages.swift
//  Woodcase
//

import Foundation

extension BatchApplier {
    /// What a move to another page did beyond the move: the boards it re-placed, and the
    /// connectors it left joining two pages.
    ///
    /// - Parameters:
    ///   - placed: The re-placed boards, as they will be.
    ///   - split: The connectors left joining two pages.
    ///   - document: The document before it.
    static func pageCrossing(placed: [PenNode], split: [String], in document: EditableDocument) -> [WriteDivergence] {
        var found = placed.compactMap { moved in
            document.node(id: moved.id).flatMap { placement(of: moved, from: $0, coordinates: .authored) }
        }
        if !split.isEmpty {
            let list = split.joined(separator: ", ")
            found.append(WriteDivergence(
                kind: .splitConnectors,
                target: list,
                requested: "a move to another page",
                applied: "connectors joining two pages",
                note: "the connectors \(list) now join two pages, which draws nothing; move their other "
                    + "ends too, or delete them"
            ))
        }
        return found
    }

    /// What a write that authored connectors left joining two pages: those it inserted or
    /// swapped in, and those whose ends it set, with an end on a page other than theirs.
    ///
    /// A move is not asked here: ``pageCrossing(placed:split:in:)`` reports what it splits.
    ///
    /// - Parameters:
    ///   - operations: The write's edits, applied.
    ///   - document: The document after them.
    /// - Returns: One divergence naming every such connector, or `nil` for none.
    static func connectorsSplit(by operations: [EditOperation], in document: EditableDocument) -> WriteDivergence? {
        var written: [String] = []
        func collect(_ node: PenNode) {
            if case .connection = node.kind {
                written.append(node.id)
            }
            node.kind.inlineChildren.forEach(collect)
        }
        for operation in operations {
            switch operation {
            case let .insertNode(insert):
                collect(insert.node)
            case let .replaceSubtree(replace):
                collect(replace.node)
            case let .setProperties(set) where set.properties.keys.contains(where: isConnectorEnd):
                written.append(set.nodeID)
            default:
                break
            }
        }
        let split = written.reduce(into: [String]()) { found, id in
            if !found.contains(id), !document.foreignEndPageIDs(ofConnector: id).isEmpty {
                found.append(id)
            }
        }
        guard !split.isEmpty else { return nil }
        let list = split.joined(separator: ", ")
        return WriteDivergence(
            kind: .splitConnectors,
            target: list,
            requested: "a connector",
            applied: "connectors joining two pages",
            note: "the connectors \(list) join two pages, which draws nothing; put both their ends on "
                + "their page, or delete them"
        )
    }

    /// Whether a property key writes one of a connector's ends.
    private static func isConnectorEnd(_ key: String) -> Bool {
        ["kind.source", "kind.target"].contains { key == $0 || key.hasPrefix($0 + ".") }
    }
}
