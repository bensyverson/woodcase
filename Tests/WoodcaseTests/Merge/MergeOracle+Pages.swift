//
//  MergeOracle+Pages.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// The oracle's page rules: existence, header fields and order.
extension MergeOracle {
    func pages() -> [String] {
        pageExistence() + pageHeaders() + pageOrder()
    }

    private func pageExistence() -> [String] {
        var out: [String] = []
        let ids = Set([base, ours, theirs, merged].flatMap { $0.pages.map(\.id) })
        for id in ids.sorted() {
            let (inBase, inOurs, inTheirs, inMerged) = (
                base.page(id: id) != nil, ours.page(id: id) != nil, theirs.page(id: id) != nil, merged.page(id: id) != nil
            )
            let subject = MergeConflict.Subject.pageExistence(pageID: id)
            switch (inBase, inOurs, inTheirs) {
            case (_, true, true), (false, true, false):
                if !inMerged {
                    out.append("page \(id): ours holds it, the merge dropped it")
                }
            case (true, false, _):
                if inMerged {
                    out.append("page \(id): ours deleted it, the merge kept it")
                }
            case (false, false, true):
                if !inMerged, !reported(subject, [.addedTwice]) {
                    out.append("page \(id): theirs added it, the merge dropped it unreported")
                }
            case (true, true, false):
                let kept: Set<MergeConflict.Kind> = [.editedLocallyDeletedExternally, .componentKeptForLocalInstance, .lastPageKept]
                if inMerged, !reported(subject, kept) {
                    out.append("page \(id): theirs deleted it, the merge kept it unreported")
                }
            case (false, false, false):
                if inMerged {
                    out.append("page \(id): neither side holds it, the merge does")
                }
            }
        }
        return out
    }

    private func pageHeaders() -> [String] {
        var out: [String] = []
        for page in merged.pages {
            guard let o = ours.page(id: page.id), let t = theirs.page(id: page.id) else { continue }
            let b = base.page(id: page.id)
            let name = Self.pick(b?.name, o.name, t.name)
            if page.name != name.value {
                out.append("page \(page.id).name: expected \(String(describing: name.value)), got \(String(describing: page.name))")
            }
            if name.contested, !reported(.pageName(pageID: page.id)) {
                out.append("page \(page.id).name: both changed it, unreported")
            }
            let keys = Set([b?.extras, o.extras, t.extras, page.extras].compactMap(\.self).flatMap(\.values.keys))
            for key in keys.sorted() {
                let extra = Self.pick(b?.extras[key], o.extras[key], t.extras[key])
                if page.extras[key] != extra.value {
                    out.append("page \(page.id).\(key): expected \(String(describing: extra.value))")
                }
                if extra.contested, !reported(.pageExtra(pageID: page.id, key: key)) {
                    out.append("page \(page.id).\(key): both changed it, unreported")
                }
            }
        }
        return out
    }

    private func pageOrder() -> [String] {
        guard !reported(.pageOrder) else { return [] }
        let lists = [base, ours, theirs, merged].map { $0.pages.map(\.id) }
        var out: [String] = []
        for (side, other) in [(2, 1), (1, 2)] where lists[other] == lists[0] {
            guard lists[side].allSatisfy(lists[3].contains) else { continue }
            let kept = lists[3].filter(lists[side].contains)
            if kept != lists[side] {
                out.append("page order: expected \(lists[side]), got \(kept)")
            }
        }
        return out
    }
}
