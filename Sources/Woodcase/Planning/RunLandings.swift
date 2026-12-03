//
//  RunLandings.swift
//  Woodcase
//

import Foundation

/// The landing of a run in a stored destination: one ``RunLanding`` in a parent, or, on
/// the canvas, one for each page the run's nodes are on.
///
/// A move to the canvas keeps each node on its page, so an index there is counted among
/// the boards of each page separately, and the run stays side by side on each.
struct RunLandings: Friendly {
    /// The landing in a parent, under `nil`, or on each page of the canvas, by page id.
    private var landings: [String?: RunLanding]

    /// The landing of a run at `index` in a parent, or on the canvas.
    ///
    /// - Parameters:
    ///   - index: Where the run's first node goes, counted with the moving nodes taken
    ///     out; `nil` puts the run last.
    ///   - parentID: The new parent's stored id, or `nil` for the canvas.
    ///   - pageIDs: On the canvas, the pages the run lands on; ignored in a parent.
    ///   - moving: The run's nodes.
    ///   - document: The document, as it stands.
    /// - Throws: ``EditingError/invalidIndex(index:count:)`` for an index past the
    ///   children left in the parent, or on one of the pages, once the run is out.
    init(
        index: Int?, in parentID: String?, pageIDs: [String], moving: [String], of document: EditableDocument
    ) throws(EditingError) {
        let run = Set(moving)
        guard let parentID else {
            var byPage: [String?: RunLanding] = [:]
            for page in pageIDs where byPage[page] == nil {
                byPage[page] = try RunLanding(index: index, among: document.rootList(onPage: page), moving: run)
            }
            landings = byPage
            return
        }
        landings = try [nil: RunLanding(index: index, among: document.childIDs(of: parentID), moving: run)]
    }

    /// Lands the run's next node: the index its single move or insert takes, or `nil`
    /// to put it last when the run has no index.
    ///
    /// - Parameters:
    ///   - id: The node, by the id it has in the new parent after landing.
    ///   - pageID: On the canvas, the page it lands on; `nil` in a parent.
    mutating func land(_ id: String, onPage pageID: String?) -> Int? {
        landings[pageID]?.land(id)
    }
}
