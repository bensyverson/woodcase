//
//  BatchErrorMessage+NotFound.swift
//  Woodcase
//

import Foundation

/// How a refusal of an address that matched nothing lists what it was near.
extension BatchErrorMessage {
    /// How many candidates an address refusal spells out before counting the rest.
    static let listedNearMissLimit = 5

    /// What a missed address says about its candidates.
    ///
    /// A candidate that ends in the address's own last segment is a node with that name
    /// elsewhere in the document; one that does not is a spelling the caller was near.
    /// When every near candidate has the same name, the spelling is settled and the
    /// trouble is that the name is not unique, so the sentence names it once, counts
    /// the nodes that carry it and says how to address one. A list longer than
    /// ``listedNearMissLimit`` says how many it left out rather than stopping silently.
    ///
    /// - Parameters:
    ///   - address: The address as written.
    ///   - nearMisses: Every candidate the walk found, sorted.
    /// - Returns: The statement half of the refusal.
    static func notFound(_ address: String, nearMisses: [NodeAddressCandidate]) -> String {
        let statement = "\(address) matches no node in this document"
        guard let first = nearMisses.first else { return statement }
        let written = address.split(separator: NodeAddress.separator).last.map(String.init)
        let names = Set(nearMisses.map { leafName(of: $0) })
        if names.contains(where: { $0 == written }) {
            return "\(statement); nodes with that name: \(cappedList(nearMisses))"
        }
        if nearMisses.count > 1, names.count == 1 {
            return "\(statement); did you mean `\(leafName(of: first))`? \(nearMisses.count) nodes have "
                + "that name: \(cappedList(nearMisses)) — address one by its id, as "
                + "`\(NodeAddress.marker(forID: first.id))`, or by its path"
        }
        return "\(statement); did you mean \(cappedList(nearMisses))?"
    }

    /// The candidates as ``list(_:)`` spells them, cut at ``listedNearMissLimit`` with a
    /// count of the rest.
    private static func cappedList(_ candidates: [NodeAddressCandidate]) -> String {
        let listed = list(Array(candidates.prefix(listedNearMissLimit)))
        let rest = candidates.count - listedNearMissLimit
        return rest > 0 ? "\(listed), and \(rest) more" : listed
    }

    /// The last segment of a candidate's name path: the node's own name.
    private static func leafName(of candidate: NodeAddressCandidate) -> String {
        candidate.path.split(separator: NodeAddress.separator).last.map(String.init) ?? candidate.path
    }
}
