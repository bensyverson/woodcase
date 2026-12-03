//
//  PenDocument+StructureRepair.swift
//  Woodcase
//

import Foundation

/// Repairs a file whose pages or ids break the format's rules, so that nothing in it is
/// dropped on the next write: a page written inside a page or a node, and an id two
/// nodes or pages hold.
extension PenDocument {
    /// This document with nested pages made pages of their own and every repeated id
    /// renamed.
    ///
    /// - Parameter diagnostics: Told of every repair.
    /// - Returns: The repaired document; `self` when there is nothing to repair.
    func repairingStructure(diagnostics: PenDiagnosticCollector?) -> PenDocument {
        promotingNestedPages(diagnostics: diagnostics).renamingRepeatedIDs(diagnostics: diagnostics)
    }

    // MARK: - Nested pages

    /// Moves every page found inside a page, at any depth, out into a page of its own,
    /// after the pages already there. The model has no page inside a page, and Pen moves
    /// one out when it opens the file, in this order: page by page, the pages directly
    /// inside it last first, each taking its turn after those found before it.
    private func promotingNestedPages(diagnostics: PenDiagnosticCollector?) -> PenDocument {
        guard Self.holdsNestedPage(allPageChildren) else { return self }
        var result = pages
        var position = 0
        while position < result.count {
            let found = Self.nestedPages(lastFirst: result[position].children)
            result[position].children = PenTreeRewrite.rewrite(result[position].children, context: ()) { node, _ in
                Self.page(from: node) == nil ? .descend(node, ()) : .drop
            }
            for nested in found {
                diagnostics?.warn(
                    "A page was nested inside the page \"\(result[position].name ?? result[position].id)\"; "
                        + "made a page of its own.",
                    stage: .migration, nodeID: nested.id
                )
            }
            result += found
            position += 1
        }
        var repaired = self
        repaired.pages = result
        return repaired
    }

    /// The pages directly inside a forest, through any nodes but not through each other,
    /// the last written first.
    private static func nestedPages(lastFirst nodes: [PenNode]) -> [PenPage] {
        var found: [PenPage] = []
        var pending = nodes
        while let node = pending.popLast() {
            if let nested = page(from: node) {
                found.append(nested)
            } else {
                pending += node.kind.inlineChildren
            }
        }
        return found
    }

    private static func holdsNestedPage(_ nodes: [PenNode]) -> Bool {
        var pending = nodes
        while let node = pending.popLast() {
            if case let .unknown(typeName, _) = node.kind, typeName == PenPage.typeName {
                return true
            }
            pending += node.kind.inlineChildren
        }
        return false
    }

    /// The page a node of type `page` is, read as the unknown node it decoded to.
    private static func page(from node: PenNode) -> PenPage? {
        guard case let .unknown(typeName, _) = node.kind, typeName == PenPage.typeName,
              let data = try? JSONEncoder().encode(node)
        else { return nil }
        return try? JSONDecoder().decode(PenPage.self, from: data)
    }

    // MARK: - Repeated ids

    /// Renames every node and page holding an id another keeps.
    ///
    /// Of the nodes sharing an id the first reusable one keeps it, else the first, so
    /// every `ref` goes on naming what it drew; Pen keeps the first, which can retarget
    /// one. A node keeps an id over a page. A renamed id is the old one with `-2`, `-3`
    /// and so on, the same every time the file is read.
    private func renamingRepeatedIDs(diagnostics: PenDiagnosticCollector?) -> PenDocument {
        var occurrences: [String: [Bool]] = [:]
        var pending = Array(allPageChildren.reversed())
        while let node = pending.popLast() {
            occurrences[node.id, default: []].append(node.common.reusable == true)
            pending += node.kind.inlineChildren.reversed()
        }
        let nodeRepeats = occurrences.values.contains { $0.count > 1 }
        let pageIDs = pages.map(\.id)
        let pageRepeats = Set(pageIDs).count < pageIDs.count || pageIDs.contains { occurrences[$0] != nil }
        guard nodeRepeats || pageRepeats else { return self }

        var taken = Set(occurrences.keys).union(pageIDs)
        let fresh = { (id: String) -> String in
            var number = 2
            while taken.contains("\(id)-\(number)") {
                number += 1
            }
            taken.insert("\(id)-\(number)")
            return "\(id)-\(number)"
        }

        var seen: [String: Int] = [:]
        var result = mappingPageChildren { children in
            PenTreeRewrite.rewrite(children, context: ()) { node, _ in
                guard let holders = occurrences[node.id], holders.count > 1 else { return .descend(node, ()) }
                let index = seen[node.id, default: 0]
                seen[node.id] = index + 1
                guard index != (holders.firstIndex(of: true) ?? 0) else { return .descend(node, ()) }
                let id = fresh(node.id)
                diagnostics?.warn(
                    "Two nodes share the id \(node.id); the one \(Self.describe(node)) is now \(id).",
                    stage: .migration, nodeID: id
                )
                return .descend(PenNode(id: id, common: node.common, kind: node.kind, extras: node.extras), ())
            }
        }
        var claimed = Set(occurrences.keys)
        for index in result.pages.indices {
            let id = result.pages[index].id
            guard !claimed.insert(id).inserted else { continue }
            result.pages[index].id = fresh(id)
            diagnostics?.warn(
                "The page \"\(result.pages[index].name ?? id)\" repeats the id \(id); it is now \(result.pages[index].id).",
                stage: .migration, nodeID: result.pages[index].id
            )
        }
        return result
    }

    private static func describe(_ node: PenNode) -> String {
        node.common.name.map { "named \"\($0)\"" } ?? "written later"
    }
}
