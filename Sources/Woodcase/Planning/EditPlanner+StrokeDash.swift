//
//  EditPlanner+StrokeDash.swift
//  Woodcase
//

import Foundation

/// Holding a write to a stroke's dash to what every target can draw.
///
/// A dash is at most ``PenStrokeDash/maximumLengths`` non-negative lengths, not all zero
/// (``PenStrokeDash``). Pen has no dash offset, so a write of `kind.strokeDashOffset` is
/// refused (``refuseRetiredDashOffset(in:address:)``). A dash on a per-side stroke is
/// allowed: Pen cuts each side's band by the same fitted dashes (leaf jCIsgI retired the
/// 2026-10-14 refusal). An empty dash is solid, and allowed anywhere. Only what the write changes is judged, as everywhere else: a file that
/// already holds one is told by lint (`stroke-dash-ignored`), not refused.
extension EditPlanner {
    /// Refuses a write that leaves a node with a dash no target can draw.
    ///
    /// - Parameters:
    ///   - props: The write, deep metadata keys already folded onto `common.metadata`.
    ///   - node: The node written, for the values it holds now.
    ///   - address: The address as written, for the refusal.
    /// - Throws: ``EditRefusal`` with ``EditRefusal/Code/invalidForm`` or
    ///   ``EditRefusal/Code/outOfRange``.
    static func checkStrokeDash(_ props: [String: AnyCodable], on node: PenNode, address: String) throws {
        let current = node.common.metadata
        // A write that empties the metadata folds to `null`: the node then holds none.
        let written: PenMetadata? = switch props[NodePropertyCodec.metadataPath] {
        case let .dictionary(object)?: PenMetadata(object: object)
        case .null?: PenMetadata(object: [:])
        default: nil
        }
        let dashPath = PenMetadata.WoodcaseKey.strokeDash.propertyPath

        let newDash = changed(.strokeDash, in: written, from: current)
        if let newDash, let problem = PenStrokeDash.problem(in: newDash) {
            throw EditRefusal(
                code: problem == .notNumbers ? .invalidForm : .outOfRange,
                address: address, property: dashPath, expected: PenStrokeDash.writtenForm,
                suggestion: "\(dashPath)=[8, 4]",
                message: "\(address)'s \(dashPath) \(PenPostIt.json(newDash)) \(problem.reason)."
            )
        }
    }

    /// The natural path Woodcase once offered for a dash's phase.
    static let retiredDashOffsetPath = "kind.strokeDashOffset"

    /// Refuses a write of the retired `kind.strokeDashOffset`: Pen's schema has no dash
    /// offset, so no target draws one. A file that holds the key keeps it, and
    /// `common.metadata.woodcase.strokeDashOffset=null` removes it.
    ///
    /// - Parameters:
    ///   - properties: The write as the caller spelled it.
    ///   - address: The address as written, for the refusal.
    /// - Throws: ``EditRefusal`` with ``EditRefusal/Code/unknownProperty``.
    static func refuseRetiredDashOffset(in properties: [String: AnyCodable], address: String) throws {
        guard properties[retiredDashOffsetPath] != nil else { return }
        throw EditRefusal(
            code: .unknownProperty, address: address, property: retiredDashOffsetPath,
            message: "\(address) cannot take \(retiredDashOffsetPath): Pen has no dash offset, so a stroke "
                + "always starts at the beginning of its dash. A file that still holds one keeps it, ignored; "
                + "remove it with common.metadata.woodcase.strokeDashOffset=null."
        )
    }

    /// The value the write gives `key`, when it writes one that differs from what the node
    /// holds; `nil` when it leaves the key as it was or removes it.
    private static func changed(
        _ key: PenMetadata.WoodcaseKey, in written: PenMetadata?, from current: PenMetadata?
    ) -> AnyCodable? {
        guard let written, let value = written[woodcase: key], value != .null, value != current?[woodcase: key]
        else { return nil }
        return value
    }
}
