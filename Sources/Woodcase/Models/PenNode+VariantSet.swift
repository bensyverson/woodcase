//
//  PenNode+VariantSet.swift
//  Woodcase
//

import Foundation

public extension PenNode {
    /// Whether the node is a variants set (format 2.25).
    var isVariantSet: Bool {
        if case let .frame(data) = kind {
            return data.role == .variants
        }
        return false
    }

    /// Whether a `ref` can name the node: a component (`reusable: true`), a variant (an
    /// axis map as `reusable`) or a variants set.
    var isComponentDefinition: Bool {
        common.marksComponent || isVariantSet
    }
}

public extension PenNodeCommon {
    /// Whether `reusable` itself makes the node a component: `true`, or the axis values
    /// of a variant. A variants set is one by its type (``PenNode/isComponentDefinition``).
    var marksComponent: Bool {
        switch reusable {
        case .flag(true), .variantValues: true
        case .flag(false), .variantAxes, nil: false
        }
    }
}
