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
        var asked: [String: String] = [:]
        for (axis, values) in axes {
            let wanted = requested?[axis].flatMap { values.contains($0) ? $0 : nil }
            asked[axis] = wanted ?? values.first
        }
        let match = members.first { member in member.values.allSatisfy { asked[$0.key] == $0.value } }
        return (match ?? members.first)?.id
    }
}
