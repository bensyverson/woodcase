//
//  DocumentLinter+Variants.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/variantUndeclared``, ``LintCheck/variantShadowed`` and
/// ``LintCheck/variantNoMatch`` checks: what Pen reads differently from what a file
/// seems to say about its variants.
extension DocumentLinter {
    /// The variant findings of one row, read from the node as the file writes it.
    ///
    /// - Parameters:
    ///   - row: The row; one inside an instance reports nothing, since its definition does.
    ///   - context: The lint's context.
    /// - Returns: The findings.
    static func variantFindings(_ row: TreeRow, in context: Context) -> [LintFinding] {
        guard let node = context.document.nodes[row.id] else { return [] }
        var found = memberFindings(row, node: node, in: context)
        if case let .ref(data) = node.kind {
            found += requestFindings(row, ref: data.ref, asked: data.variant ?? [:], explicit: data.variant != nil, verb: "asks", in: context)
            for ask in context.document.overrideVariantAsks(of: data, ownerID: node.id) {
                found += requestFindings(
                    row, ref: ask.ref, asked: ask.variant, explicit: true,
                    verb: "overrides `\(ask.nodeID)` to ask", in: context
                )
            }
        }
        return found
    }

    /// What is wrong with a node's place among a set's variants.
    private static func memberFindings(_ row: TreeRow, node: PenNode, in context: Context) -> [LintFinding] {
        guard node.common.marksComponent, !node.isVariantSet else { return [] }
        let written: [String: String] = if case let .variantValues(values) = node.common.reusable {
            values
        } else {
            [:]
        }
        guard let setID = context.document.variantSetID(owning: node.id), let set = context.components[setID] else {
            guard !written.isEmpty else { return [] }
            return [finding(
                .variantUndeclared, row,
                "writes the axis values \(listed(written)) but is in no variants set, so Pen reads it as "
                    + "reusable: true."
            )]
        }
        var found: [LintFinding] = []
        if case let .undeclared(_, axis, value, declared)? = EditableDocument.undeclared(written, by: set) {
            found.append(finding(
                .variantUndeclared, row,
                "asks for \(axis)=\(value), which \(named(set)) does not declare (it declares "
                    + "\(BatchErrorMessage.declaredList(declared))), so Pen drops it."
            ))
        }
        let variants = ComponentVariantSet(set)
        if let earlier = variants.shadower(of: node.id) {
            found.append(finding(
                .variantShadowed, row,
                "is never drawn: \(context.document.namePath(of: earlier.id)) (\(earlier.id)) comes first in "
                    + "\(named(set)) and matches every choice of axis values this one would."
            ))
        }
        return found
    }

    /// What is wrong with what a `ref` asks of the set it draws.
    private static func requestFindings(
        _ row: TreeRow, ref: String, asked: [String: String], explicit: Bool, verb: String, in context: Context
    ) -> [LintFinding] {
        switch context.document.variantTarget(of: ref) {
        case .unknown:
            return []
        case let .plain(id):
            guard !asked.isEmpty else { return [] }
            return [finding(
                .variantUndeclared, row,
                "\(verb) for \(listed(asked)), but `\(id)` is not a variants set, so it is ignored."
            )]
        case let .variant(setID):
            guard !asked.isEmpty else { return [] }
            return [finding(
                .variantUndeclared, row,
                "\(verb) for \(listed(asked)), but it names a variant, whose own values replace that. Point it "
                    + "at the set `\(setID)` to choose."
            )]
        case let .set(target):
            guard let set = context.components[target.id] else { return [] }
            var found: [LintFinding] = []
            if case let .undeclared(_, axis, value, declared)? = EditableDocument.undeclared(asked, by: set) {
                found.append(finding(
                    .variantUndeclared, row,
                    "\(verb) for \(axis)=\(value), which \(named(set)) does not declare (it declares "
                        + "\(BatchErrorMessage.declaredList(declared))), so the axis takes its first value."
                ))
            }
            // A ref through an alias that asks nothing of its own inherits the
            // alias's request, which the alias reports.
            guard explicit || ref == set.id else { return found }
            return found + matchFindings(row, asked: asked, of: set, verb: verb, in: context)
        }
    }

    private static func matchFindings(
        _ row: TreeRow, asked: [String: String], of set: PenNode, verb: String, in context: Context
    ) -> [LintFinding] {
        let variants = ComponentVariantSet(set)
        guard let first = variants.members.first else {
            return [finding(.variantNoMatch, row, "draws nothing: \(named(set)) has no variants.")]
        }
        guard variants.match(asking: asked) == nil else { return [] }
        let request = asked.isEmpty ? "the default of every axis" : listed(asked)
        return [finding(
            .variantNoMatch, row,
            "\(verb) \(named(set)) for \(request), which no variant matches, so it draws the first, "
                + "\(context.document.namePath(of: first.id)) (\(first.id))."
        )]
    }

    private static func named(_ set: PenNode) -> String {
        "`\(set.common.name ?? set.id)` (\(set.id))"
    }

    private static func listed(_ values: [String: String]) -> String {
        values.keys.sorted().map { "\($0)=\(values[$0] ?? "")" }.joined(separator: " ")
    }
}
