//
//  EditableDocument+Pages.swift
//  Woodcase
//

import Foundation

/// The pages an ``EditableDocument`` carries beside its flat store.
///
/// The store holds one list of roots, the first page's. Everything else about the
/// document's pages is carried as written and put back by ``EditableDocument/materialize()``,
/// so no path through the store drops a page.
extension EditableDocument {
    /// Splits a document's pages into the first page's own keys and the pages carried
    /// whole.
    static func carriedPages(of document: PenDocument) -> (first: PenPage, others: [PenPage]) {
        var first = document.pages.first ?? PenPage()
        first.children = []
        return (first, Array(document.pages.dropFirst()))
    }

    /// What to tell a reader of a document with pages it will not see, or `nil` for a
    /// document of one page.
    package var skippedPagesNotice: String? {
        PenDocument(pages: [firstPageShell] + otherPages).skippedPagesMessage
    }

    /// Every page id, and every id on a page the store does not hold: ids no new node
    /// may take.
    var pageNodeIDs: Set<String> {
        PenDocument.ids(in: otherPages.flatMap(\.children))
            .union(otherPages.map(\.id))
            .union([firstPageShell.id])
    }

    /// The components on pages two and up, by id: a `ref` on the first page may name
    /// one.
    var carriedComponents: [String: PenNode] {
        PenRefExpander.buildRegistry(from: otherPages.flatMap(\.children))
    }

    /// What the store carries of a document's pages: everything but the first page's
    /// nodes.
    typealias CarriedPages = (first: PenPage, others: [PenPage])

    /// The pages this document carries.
    var carried: CarriedPages {
        (firstPageShell, otherPages)
    }

    /// Whether merging `other` into this document would leave a page of either behind:
    /// the pages past the first differ, or either has several and the first page's own
    /// keys differ. A one-page document's page name alone does not count.
    ///
    /// - Parameter other: The other version.
    /// - Returns: `true` when a merge must refuse.
    func pagesDiffer(from other: EditableDocument) -> Bool {
        otherPages != other.otherPages
            || (!otherPages.isEmpty && firstPageShell != other.firstPageShell)
    }

    /// Takes the pages of another version of the document, as a merge of a file that
    /// changed them does: no edit changes a page, so the file's are the newer.
    ///
    /// - Parameter other: The version to take them from.
    func adoptPages(of other: EditableDocument) {
        take(other.carried)
    }

    /// Replaces the carried pages, as ``adoptPages(of:)`` does, or as taking that back does.
    ///
    /// - Parameter pages: The pages to carry.
    func take(_ pages: CarriedPages) {
        guard firstPageShell != pages.first || otherPages != pages.others else { return }
        firstPageShell = pages.first
        otherPages = pages.others
        _expansionCache?.invalidateAll()
        _overrideKeys.removeAll()
        _layoutCache?.invalidateAll()
    }
}

extension PenDocument {
    /// A document's pages put back together: the first page's keys around `roots`, then
    /// the carried pages.
    static func pages(first: PenPage, roots: [PenNode], others: [PenPage]) -> [PenPage] {
        var first = first
        first.children = roots
        return [first] + others
    }
}
