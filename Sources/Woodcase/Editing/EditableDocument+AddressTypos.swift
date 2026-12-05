//
//  EditableDocument+AddressTypos.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// The nodes an address with a mistyped segment probably meant.
    ///
    /// The typo is read against what the walk could have stepped to: the children of the
    /// nodes it had reached (or, when the first segment missed, every node in the
    /// document). Each near name is then walked on through the segments that followed it,
    /// so `Dashboard/Heder/Title` answers with the `Title` the corrected path reaches,
    /// not with `Header`. Where the rest of the path reaches nothing, the near node
    /// itself is the answer.
    ///
    /// - Parameters:
    ///   - cursors: Where the walk stood when the segment matched nothing, or `nil` when
    ///     the first segment missed and any node may have been meant.
    ///   - segment: The segment that matched nothing.
    ///   - remaining: The segments written after it.
    /// - Returns: The candidates, sorted, or `nil` when no name is near the segment.
    func typoNearMisses(
        from cursors: [AddressCursor]?,
        segment: String,
        then remaining: [String]
    ) -> [NodeAddressCandidate]? {
        let named: [(name: String, cursor: AddressCursor)] = if let cursors {
            cursors.flatMap(steps(from:))
                .filter { !$0.skippedContainers }
                .compactMap { cursor in
                    (cursor.injected ?? componentNode(cursor.nodeID))?.common.name.map { ($0, cursor) }
                }
        } else {
            nodes.compactMap { id, node in
                node.common.name.map { ($0, AddressCursor(refChain: [], nodeID: id)) }
            }
        }
        let near = Set(NearMiss.nearest(to: segment, among: named.map(\.name)))
        guard !near.isEmpty else { return nil }

        let seeds = named.filter { near.contains($0.name) }.map(\.cursor)
        let reached = targets(from: seeds, through: remaining)
        let found = candidates(reached.isEmpty ? seeds.map(\.resolved) : reached)
        return Array(found.prefix(Self.nearMissLimit))
    }

    /// The most near misses an address error lists.
    static var nearMissLimit: Int {
        5
    }
}
