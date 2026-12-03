//
//  OpSequencer+Pages.swift
//  Woodcase
//

import Foundation

/// The page phases: headers and new pages first, removed pages and the order last, and
/// the holding pages that let an id pass between a page and a node.
extension OpSequencer {
    /// Rewrites changed headers, frees each page id a new node takes, and inserts the
    /// new pages, empty. A new page whose id a doomed node holds is only staged.
    mutating func preparePages() {
        for page in finalPages {
            guard let local = ours.page(id: page.id), local.header != page.header else { continue }
            operations.append(.updatePage(EditOperation.UpdatePage(pageID: page.id, name: page.name, extras: page.extras)))
        }
        freeReusedPageIDs()
        for page in finalPages where ours.page(id: page.id) == nil {
            if ours.nodes[page.id] != nil {
                stagedPages[page.id] = insertHoldingPage()
            } else {
                insert(page)
            }
        }
    }

    /// Deletes each doomed page whose id a new node takes, its boards waiting on a
    /// holding page for the passes that move or delete them.
    private mutating func freeReusedPageIDs() {
        let kept = Set(finalPages.map(\.id))
        let reused = ours.pages.map(\.id).filter { !kept.contains($0) && isNew($0) && resolution.nodes[$0] != nil }
        guard !reused.isEmpty else { return }
        let holding = insertHoldingPage()
        for page in reused {
            for id in pageLists[page] ?? [] {
                move(id, to: .page(holding), at: pageLists[holding]?.count ?? 0)
            }
            delete(page: page)
        }
    }

    /// Inserts each staged page, its id free now, and moves its boards onto it.
    mutating func insertStagedPages() {
        for page in finalPages {
            guard let holding = stagedPages.removeValue(forKey: page.id) else { continue }
            insert(page)
            for (index, id) in (pageLists[holding] ?? []).enumerated() {
                move(id, to: .page(page.id), at: index)
            }
        }
    }

    /// Deletes the pages the merge removes and the holding pages, all empty by now.
    mutating func removePages() {
        let kept = Set(finalPages.map(\.id))
        for page in pageOrder where !kept.contains(page) {
            delete(page: page)
        }
    }

    /// Moves the pages into the merged order.
    mutating func orderPages() {
        for (index, page) in finalPages.enumerated() where pageOrder.indices.contains(index) && pageOrder[index] != page.id {
            operations.append(.movePage(EditOperation.MovePage(pageID: page.id, index: index)))
            pageOrder.removeAll { $0 == page.id }
            pageOrder.insert(page.id, at: index)
        }
    }

    // MARK: - Shared

    /// Appends a page, without nodes.
    private mutating func insert(_ page: EditablePage) {
        operations.append(.insertPage(EditOperation.InsertPage(page: page.header)))
        pageOrder.append(page.id)
        pageLists[page.id] = []
    }

    /// Appends a holding page under an id none of the three documents uses.
    private mutating func insertHoldingPage() -> String {
        var number = holdingPages.count
        var id: String
        repeat {
            number += 1
            id = "mergeHold\(number)"
        } while ours.isIDInUse(id) || theirs.isIDInUse(id)
        holdingPages.append(id)
        insert(EditablePage(id: id, name: id))
        return id
    }

    /// Deletes an empty page.
    private mutating func delete(page: String) {
        operations.append(.deletePage(EditOperation.DeletePage(pageID: page, instances: .refuseDrawn)))
        pageOrder.removeAll { $0 == page }
        pageLists[page] = nil
    }
}
