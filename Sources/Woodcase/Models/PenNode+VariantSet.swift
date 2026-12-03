//
//  PenNode+VariantSet.swift
//  Woodcase
//

import Foundation

public extension PenNode {
    /// The `type` of a component variants set (format 2.25), which this build keeps as
    /// written but does not model yet.
    static let variantSetTypeName = "variants"

    /// Whether the node is a variants set.
    var isVariantSet: Bool {
        if case let .unknown(typeName, _) = kind {
            return typeName == Self.variantSetTypeName
        }
        return false
    }
}
