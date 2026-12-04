//
//  CRDTDocument+PageDerivation.swift
//  Woodcase
//

import Foundation

/// Which pages a replica shows, derived from its state alone, so replicas that have seen
/// the same operations show the same pages.
///
/// A page is live when its kind register says page and its id is not deleted. They show
/// in the order of the ``CRDTDocument/rootListID`` list, a page listed twice at its first
/// entry, any live page the list does not hold after the others by id.
///
/// A replica never shows no page. When concurrent deletes leave none live, the page whose
/// delete is newest is the **kept page**: shown as live, with the header its record holds,
/// holding no board its deleter deleted. It is derived, not recreated: a board put on it
/// stays while no other page is live, and once one is, the kept page drops and its boards
/// settle on the first page.
extension CRDTDocument {
    /// The pages the replica shows, in order, without their boards. Never empty.
    var derivedPages: [PenPage] {
        derivedPageIDs.map(pageHeader)
    }

    /// Whether the replica shows a page only because it would otherwise show none.
    ///
    /// - Parameter pageID: The page.
    /// - Returns: `true` for the kept page.
    func isKeptPage(_ pageID: String) -> Bool {
        livePageIDs.isEmpty && keptPageID == pageID
    }

    /// The ids of the pages the replica shows, in order.
    private var derivedPageIDs: [String] {
        let live = livePageIDs
        guard !live.isEmpty else { return [keptPageID] }
        var seen = Set<String>()
        let listed = (childrenLists[Self.rootListID]?.elements ?? []).filter { live.contains($0) && seen.insert($0).inserted }
        return listed + live.subtracting(seen).sorted()
    }

    /// Every page that is not deleted.
    private var livePageIDs: Set<String> {
        Set(pageRecords.keys.filter { isPage($0) && !tombstones.contains($0) })
    }

    /// The page to show when none is live: the one whose delete is newest. A replica
    /// every one of whose page ids a newer create has turned into a node — each reused
    /// by a collaborator that had deleted it — shows an empty page under the first
    /// unused migration id.
    private var keptPageID: String {
        let deleted = pageRecords.keys.filter(isPage).compactMap { pageID in
            existenceTimestamps[pageID].map { (time: $0, pageID: pageID) }
        }
        if let newest = deleted.max(by: { $0.time < $1.time }) {
            return newest.pageID
        }
        return PenPage.newID(avoiding: Set(kinds.filter { $0.value.value == .node }.keys))
    }

    /// A page's header as its record holds it, or the default header for an id with none.
    private func pageHeader(_ pageID: String) -> PenPage {
        guard let record = pageRecords[pageID] else { return PenPage(id: pageID) }
        return PenPage(id: pageID, name: record.name.value, children: [], extras: record.extras.value)
    }
}
