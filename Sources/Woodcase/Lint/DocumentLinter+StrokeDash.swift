//
//  DocumentLinter+StrokeDash.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/strokeDashIgnored`` check.
///
/// A node's `metadata.woodcase.strokeDash` is drawn only where every target can draw it
/// (``PenNode/strokeDash``): as at most sixteen non-negative lengths, not all zero. A
/// per-side stroke's dash draws, fitted to each side as Pen draws it. An edit refuses anything else; a file can
/// still hold it, written by hand or by another tool, and then the stroke draws solid on
/// every target. The finding says which, and how to make it draw. A retired
/// `strokeDashOffset` a file still holds is named as ignored too, since Pen has no dash
/// offset.
extension DocumentLinter {
    /// The `metadata.woodcase` key that once held a dash's phase.
    private static let retiredDashOffsetKey = "strokeDashOffset"

    /// A finding when a node's dash is drawn solid.
    ///
    /// - Parameters:
    ///   - row: The row the node renders at, for the finding's id and path.
    ///   - node: The node as it renders.
    /// - Returns: At most one finding.
    static func strokeDashIgnored(_ row: TreeRow, node: PenNode) -> [LintFinding] {
        guard PenLayoutEngine.strokable(node)?.stroke != nil else { return [] }
        var found: [LintFinding] = []
        if let value = node.common.metadata?[woodcase: .strokeDash], value != .null,
           let problem = PenStrokeDash.problem(in: value)
        {
            let key = PenMetadata.WoodcaseKey.strokeDash.propertyPath
            found.append(finding(
                .strokeDashIgnored, row,
                "has a \(key) that \(problem.reason), so its stroke draws solid. Write "
                    + "\(PenStrokeDash.writtenForm)."
            ))
        }
        if case let .dictionary(keys)? = node.common.metadata?.extensions[PenMetadata.woodcaseNamespace],
           let offset = keys[retiredDashOffsetKey], offset != .null
        {
            found.append(finding(
                .strokeDashIgnored, row,
                "has a \(retiredDashOffsetKey) that is ignored: Pen has no dash offset, so its stroke "
                    + "starts at the beginning of its dash. Remove it with "
                    + "common.metadata.woodcase.\(retiredDashOffsetKey)=null."
            ))
        }
        return found
    }
}
