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
    ///   - crossing: The planned crossing.
    ///   - document: The document before it.
    static func pageCrossing(_ crossing: EditPlanner.PageCrossing, in document: EditableDocument) -> [WriteDivergence] {
        var found = crossing.placed.compactMap { id, moved in
            document.node(id: id).flatMap { placement(of: moved, from: $0, coordinates: .authored) }
        }
        if !crossing.splitConnectorIDs.isEmpty {
            let list = crossing.splitConnectorIDs.joined(separator: ", ")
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
}
