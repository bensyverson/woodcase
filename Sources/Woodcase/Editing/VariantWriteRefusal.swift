//
//  VariantWriteRefusal.swift
//  Woodcase
//

import Foundation

/// Why an authored write of a `reusable` or a `variant` is refused: Pen would read it as
/// something other than what it says.
///
/// A file that already holds such a value still opens (lint's `variant-undeclared`), and
/// a write that leaves it as it is passes.
public enum VariantWriteRefusal: Friendly {
    /// Axes (`{axis: [value, …]}`) on a node that is no variants set.
    case axesOutsideSet

    /// Axis values (`{axis: value}`) on a node that is in no variants set.
    case valuesOutsideSet

    /// A variants set given a boolean or axis values where its axes go.
    case setTakesAxes

    /// An axis listing no values, so it has no default.
    case emptyAxis(String)

    /// An axis listing one value twice.
    case repeatedValue(axis: String, value: String)

    /// An axis, or a value of one, that the set does not declare.
    case undeclared(setID: String, axis: String, value: String, declared: [String: [String]])

    /// A `variant` on a `ref` whose component is no variants set.
    case refNotASet(targetID: String)

    /// A `variant` on a `ref` to a variant, which draws that variant's values instead.
    case refToVariant(setID: String)
}
