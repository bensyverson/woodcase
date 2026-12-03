//
//  PenDocument+SkippedContent.swift
//  Woodcase
//

import Foundation

/// What a document holds that this build reads but does not yet handle, said to whoever
/// parses it.
extension PenDocument {
    /// Notes the pages a reader will not see, and warns about every `ref` to a variants
    /// set, which is not expanded.
    ///
    /// - Parameter diagnostics: The collector.
    func noteSkippedContent(to diagnostics: PenDiagnosticCollector) {
        if let message = skippedPagesMessage {
            diagnostics.notice(message, stage: .migration)
        }
        for (ref, set) in refsToVariantSets {
            diagnostics.warn(Self.unresolvedVariantMessage(set: set), stage: .refExpansion, nodeID: ref)
        }
    }

    /// What to say about pages two and up, or `nil` for a document of one page.
    var skippedPagesMessage: String? {
        guard pages.count > 1 else { return nil }
        let names = pages.map { "\"\($0.name ?? $0.id)\"" }
        return "This document has \(pages.count) pages (\(names.joined(separator: ", "))). `woodcase render` "
            + "and `shot` draw every page; Woodcase lists, lints and generates only the first, "
            + "\(names[0]), and opens the file read-only; components on every page still resolve."
    }

    /// What to say about a `ref` naming a variants set.
    static func unresolvedVariantMessage(set: String) -> String {
        "This ref names the variants set \(set). Woodcase does not resolve variants yet: "
            + "the ref is not expanded, draws nothing and takes no override."
    }

    /// Every `ref` naming a variants set of this document, with the set it names.
    var refsToVariantSets: [(ref: String, set: String)] {
        var sets: Set<String> = []
        var refs: [(ref: String, set: String)] = []
        var pending = Array(allPageChildren.reversed())
        while let node = pending.popLast() {
            if node.isVariantSet {
                sets.insert(node.id)
            }
            if case let .ref(data) = node.kind {
                refs.append((node.id, data.ref))
            }
            pending += node.kind.inlineChildren.reversed()
        }
        return refs.filter { sets.contains($0.set) }
    }
}
