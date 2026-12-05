//
//  PenNode+StrokeDash.swift
//  Woodcase
//

import Foundation

public extension PenNode {
    /// The dash the node's stroke is drawn with, or `nil` for a solid stroke.
    ///
    /// Read from ``PenMetadata/WoodcaseKey/strokeDash``, where parsing keeps the file's
    /// `strokeDash`, and ``PenMetadata/WoodcaseKey/strokeDashOffset`` (``PenStrokeDash``). Every target draws
    /// the stroke solid where this is `nil`: no dash, an empty one, or one no target can draw
    /// (``PenStrokeDash/problem(in:)``) — an edit refuses the last, and lint's
    /// `stroke-dash-ignored` names it in a file. A rectangle's or frame's dash, per-side
    /// widths included, is fitted to each side (``PenStrokeDash/fittedDashes(along:)``). An
    /// offset that is not a number is 0.
    var strokeDash: PenStrokeDash? {
        guard let metadata = common.metadata, let value = metadata[woodcase: .strokeDash],
              let lengths = PenStrokeDash.lengths(in: value), !lengths.isEmpty
        else { return nil }
        let phase: Double = switch metadata[woodcase: .strokeDashOffset] {
        case let .int(number)?: Double(number)
        case let .double(number)? where number.isFinite: number
        default: 0
        }
        return PenStrokeDash(lengths: lengths, phase: phase)
    }
}
