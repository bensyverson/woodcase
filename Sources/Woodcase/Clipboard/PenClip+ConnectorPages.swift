//
//  PenClip+ConnectorPages.swift
//  Woodcase
//

import Foundation

extension PenClip {
    /// Each node of some subtrees → the page they land on.
    static func pages(of roots: [PenNode], on page: String) -> [String: String] {
        var pages: [String: String] = [:]
        var pending = roots
        while let node = pending.popLast() {
            pages[node.id] = page
            pending.append(contentsOf: node.kind.inlineChildren)
        }
        return pages
    }

    /// Which page each pasted connector goes to: the one its ends are on.
    struct ConnectorPages {
        /// Each pasted node → the page it lands on.
        var pasted: [String: String]

        /// The document pasted into, as it stands.
        var target: EditableDocument

        /// The page the paste lands on.
        var landing: String

        /// The connectors with their pages, without those no one page can hold: ends on
        /// two pages, or a connector that joins only nodes already on another page than
        /// the one pasted to.
        ///
        /// - Parameters:
        ///   - kept: The connectors that keep both ends, as ``ConnectorEnds`` answers.
        ///   - sources: Every connector asked about, as the clip holds it.
        /// - Returns: The connectors and their pages, the positions in `sources` they
        ///   were kept from, and the clip ids of those left out.
        func joiningNoPages(
            _ kept: (nodes: [PenNode], kept: [Int], dropped: [String]),
            from sources: [PenNode]
        ) -> (connectors: [(node: PenNode, page: String)], kept: [Int], dropped: [String]) {
            var connectors: [(node: PenNode, page: String)] = []
            var positions: [Int] = []
            var dropped = kept.dropped
            for (node, position) in zip(kept.nodes, kept.kept) {
                let ids = endIDs(of: node)
                let pages = Set(ids.compactMap { pasted[$0] ?? target.pageID(containing: $0) })
                let holdsCopy = ids.contains { pasted[$0] != nil }
                if pages.count > 1 || !holdsCopy && pages.contains(where: { $0 != landing }) {
                    dropped.append(sources[position].id)
                } else {
                    connectors.append((node, pages.first ?? landing))
                    positions.append(position)
                }
            }
            return (connectors, positions, dropped)
        }

        /// The node each end of a connector starts at.
        private func endIDs(of node: PenNode) -> [String] {
            guard case let .connection(data) = node.kind else { return [] }
            return [data.source.path, data.target.path].map { String($0.prefix { $0 != NodeAddress.separator }) }
        }
    }
}
