//
//  ComponentVariantSet.swift
//  Woodcase
//

import Foundation

/// One variants set's axes and variants, read as Pen reads them.
struct ComponentVariantSet: Friendly {
    /// One variant of a set.
    struct Member: Friendly {
        /// The variant's node id.
        var id: String

        /// The axis values it asks for. An axis left out matches every value, so a
        /// catch-all (`reusable: true`) holds none.
        var values: [String: String]
    }

    /// Each axis's values, the first the default.
    var axes: [String: [String]]

    /// The variants, in document order.
    var members: [Member]

    /// Reads a set.
    ///
    /// Its variants are the outermost reusable nodes under it; a set nested in it keeps
    /// its own. An axis or a value the set does not declare is dropped from a variant,
    /// as Pen drops it when it loads the file.
    ///
    /// - Parameter node: The variants node, with its subtree.
    init(_ node: PenNode) {
        let declared: [String: [String]] = if case let .variantAxes(axes) = node.common.reusable {
            axes
        } else {
            [:]
        }
        var members: [Member] = []
        var pending = Array(node.kind.inlineChildren.reversed())
        while let child = pending.popLast() {
            if child.isVariantSet {
                continue
            }
            guard child.common.marksComponent else {
                pending += child.kind.inlineChildren.reversed()
                continue
            }
            var values: [String: String] = [:]
            if case let .variantValues(written) = child.common.reusable {
                values = written.filter { declared[$0.key]?.contains($0.value) == true }
            }
            members.append(Member(id: child.id, values: values))
        }
        axes = declared
        self.members = members
    }

    /// The variant a `ref` asking for these axis values draws: the first whose values it
    /// meets, each axis left out — or given a value the set does not declare — taking its
    /// first value; the first variant of all when none matches.
    ///
    /// - Parameter requested: The `ref`'s `variant`.
    /// - Returns: The variant's id, or `nil` for a set with no variants.
    func variant(asking requested: [String: String]?) -> String? {
        (match(asking: requested) ?? members.first)?.id
    }

    /// The first variant whose values a request meets, as
    /// ``variant(asking:)`` reads it, or `nil` when none does.
    ///
    /// - Parameter requested: The `ref`'s `variant`.
    /// - Returns: The variant.
    func match(asking requested: [String: String]?) -> Member? {
        first(meeting: asked(by: requested))
    }

    /// Each axis's value a request asks for: the one it gives when the set declares it,
    /// else the axis's first.
    ///
    /// - Parameter requested: The `ref`'s `variant`.
    /// - Returns: The values, by axis name.
    func asked(by requested: [String: String]?) -> [String: String] {
        var asked: [String: String] = [:]
        for (axis, values) in axes {
            let wanted = requested?[axis].flatMap { values.contains($0) ? $0 : nil }
            asked[axis] = wanted ?? values.first
        }
        return asked
    }

    /// The most selections ``shadower(of:)`` reads before it gives up on a set.
    private static let selectionLimit = 4096

    /// The variant that keeps another from ever being drawn: every selection of axis
    /// values the variant would meet is met by an earlier one.
    ///
    /// - Parameter id: A variant's id.
    /// - Returns: The earlier variant meeting the first of those selections, or `nil`
    ///   when some selection draws the variant, or the set has too many to read.
    func shadower(of id: String) -> Member? {
        guard let index = members.firstIndex(where: { $0.id == id }) else { return nil }
        var selections: [[String: String]] = [members[index].values]
        for (axis, values) in axes.sorted(by: { $0.key < $1.key }) where members[index].values[axis] == nil {
            guard selections.count * values.count <= Self.selectionLimit else { return nil }
            selections = selections.flatMap { selection in
                values.map { selection.merging([axis: $0]) { _, new in new } }
            }
        }
        var shadower: Member?
        for selection in selections {
            guard let drawn = first(meeting: selection), drawn.id != id else { return nil }
            shadower = shadower ?? drawn
        }
        return shadower
    }

    private func first(meeting selection: [String: String]) -> Member? {
        members.first { member in member.values.allSatisfy { selection[$0.key] == $0.value } }
    }
}
