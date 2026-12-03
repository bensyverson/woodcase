//
//  ThreeWayResolver+Pages.swift
//  Woodcase
//

import Foundation

/// Which pages the merged document holds, their headers and their order.
extension ThreeWayResolver {
    /// Resolves the pages, once every node's fate and place is known.
    ///
    /// - A page theirs deleted goes, unless ours changed its header or a node of the
    ///   merge is still on it: one ours edited, added or moved there, or a component
    ///   kept for a local instance.
    /// - A page ours deleted stays deleted; when theirs edited or added to it, the
    ///   conflict carries theirs' page.
    /// - A page only theirs added is inserted, unless a node of the merge holds its id.
    /// - When that would leave no page, theirs' last deletion is not taken.
    mutating func resolvePages() {
        let held = heldPages()
        var surviving: Set<String> = []
        var deletedByTheirs: [String] = []
        for page in ours.pages {
            guard theirs.page(id: page.id) == nil, let original = base.page(id: page.id) else {
                surviving.insert(page.id)
                continue
            }
            let boards = held[page.id] ?? []
            guard original.header != page.header || !boards.isEmpty else {
                deletedByTheirs.append(page.id)
                continue
            }
            surviving.insert(page.id)
            reportPage(page.id, original.header == page.header ? kind(keeping: boards) : .editedLocallyDeletedExternally)
        }
        for page in theirs.pages where ours.page(id: page.id) == nil {
            if base.page(id: page.id) != nil {
                if externallyTouched(page.id) {
                    reportPage(page.id, .deletedLocallyEditedExternally)
                }
            } else if excludedPages.contains(page.id) {
                reportPage(page.id, .addedTwice)
            } else {
                surviving.insert(page.id)
            }
        }
        if surviving.isEmpty, let last = deletedByTheirs.last {
            surviving.insert(last)
            reportPage(last, .lastPageKept)
        }
        for id in pageOrder(of: surviving) {
            if let page = mergedHeader(id) {
                pages.append(page)
            }
        }
    }

    /// The top-level nodes of the merge, by the page each is on.
    private func heldPages() -> [String: [String]] {
        let candidates = Set(ours.allRootIDs).union(parentOf.keys).union(contents.keys)
        var result: [String: [String]] = [:]
        for id in candidates.sorted() where survives(id) {
            if let page = finalSlot(of: id).pageID {
                result[page, default: []].append(id)
            }
        }
        return result
    }

    /// How to report a page theirs deleted that stays for the boards on it.
    private func kind(keeping boards: [String]) -> MergeConflict.Kind {
        let within = Set(boards.flatMap(ours.descendantIDs(of:)))
        let reasons = Set(conflicts.compactMap { conflict -> MergeConflict.Kind? in
            guard case let .existence(id) = conflict.subject, within.contains(id) else { return nil }
            return conflict.kind
        })
        return reasons == [.componentKeptForLocalInstance] ? .componentKeptForLocalInstance : .editedLocallyDeletedExternally
    }

    /// Whether theirs changed a page ours deleted: its header, or anything on it.
    private func externallyTouched(_ pageID: String) -> Bool {
        guard let page = theirs.page(id: pageID), let original = base.page(id: pageID) else { return false }
        return page.header != original.header
            || page.rootIDs.flatMap(theirs.descendantIDs(of:)).contains { id in
                theirsChanges.nodes[id].map { $0.existence == .added || isEdited($0) } ?? false
            }
    }

    /// Reports a page's existence, carrying the page as the base and theirs hold it.
    private mutating func reportPage(_ pageID: String, _ kind: MergeConflict.Kind) {
        report(
            .pageExistence(pageID: pageID), kind,
            base: wholePage(pageID, of: base), theirs: wholePage(pageID, of: theirs)
        )
    }

    /// A page with its nodes as the .pen file writes it, or `nil` if the side lacks it.
    private func wholePage(_ pageID: String, of document: EditableDocument) -> AnyCodable? {
        guard let page = try? document.materializePage(pageID) else { return nil }
        return try? NodePropertyCodec.encode(page)
    }

    /// The order of the pages the merge holds, reporting a reorder both sides made
    /// differently.
    private mutating func pageOrder(of surviving: Set<String>) -> [String] {
        let (before, local, external) = (base.pages.map(\.id), ours.pages.map(\.id), theirs.pages.map(\.id))
        let outcome = SiblingOrder.merge(base: before, ours: local, theirs: external, members: surviving)
        if outcome.bothReordered {
            let list = { (ids: [String]) in AnyCodable.array(ids.map(AnyCodable.string)) }
            report(.pageOrder, .bothChanged, base: list(before), ours: list(local), theirs: list(external))
        }
        return outcome.order
    }

    /// A surviving page with its merged header: ours', taking the name and each extra
    /// only theirs changed. Its top-level nodes are the local ones until the child
    /// lists are merged.
    private mutating func mergedHeader(_ pageID: String) -> EditablePage? {
        guard var page = ours.page(id: pageID) else {
            return theirs.page(id: pageID).map { EditablePage(id: $0.id, name: $0.name, extras: $0.extras) }
        }
        guard let external = theirs.page(id: pageID) else { return page }
        let original = base.page(id: pageID)
        page.name = pick(
            .pageName(pageID: pageID), isNew: original == nil,
            base: original?.name, ours: page.name, theirs: external.name,
            written: { $0.map(AnyCodable.string) ?? .null }
        )
        let keys = Set(page.extras.values.keys).union(external.extras.values.keys)
            .union(original.map { Array($0.extras.values.keys) } ?? [])
        var extras = page.extras.values
        for key in keys.sorted() {
            extras[key] = pick(
                .pageExtra(pageID: pageID, key: key), isNew: original == nil,
                base: original?.extras[key], ours: extras[key], theirs: external.extras[key],
                written: { $0 }
            )
        }
        page.extras = PenExtras(extras)
        return page
    }

    /// One header field's merged value. Of a page both sides added, a value only one
    /// side sets is taken.
    private mutating func pick<Value: Equatable>(
        _ subject: MergeConflict.Subject, isNew: Bool, base: Value?, ours: Value?, theirs: Value?,
        written: (Value?) -> AnyCodable?
    ) -> Value? {
        if ours == theirs || !isNew && theirs == base || isNew && theirs == nil {
            return ours
        }
        if isNew ? ours == nil : ours == base {
            return theirs
        }
        report(
            subject, isNew ? .addedTwice : .bothChanged,
            base: isNew ? nil : written(base), ours: written(ours), theirs: written(theirs)
        )
        return ours
    }
}
