//
//  BatchErrorMessage+Variants.swift
//  Woodcase
//

import Foundation

extension BatchErrorMessage {
    /// Describes a refused write of variant axes, values or a `ref`'s `variant`.
    ///
    /// - Parameters:
    ///   - reason: Why it was refused.
    ///   - nodeID: The node written.
    ///   - dialect: Which grammar the remedy is written in.
    /// - Returns: A sentence naming what failed and what to do about it.
    static func describe(_ reason: VariantWriteRefusal, nodeID: String, dialect: RemedyDialect) -> String {
        let (problem, remedy) = wording(of: reason, nodeID: nodeID)
        return sentence(problem, batch: remedy, command: remedy, in: dialect)
    }

    private static func wording(of reason: VariantWriteRefusal, nodeID: String) -> (String, String) {
        switch reason {
        case .axesOutsideSet:
            (
                "`reusable` holds axes only on a variants set, and \(nodeID) is not one",
                "add a subtree of \"type\":\"variants\" holding the variants (`woodcase schema variants`)"
            )
        case .valuesOutsideSet:
            (
                "axis values select a variant inside a variants set, and \(nodeID) is in none",
                "give it `common.reusable=true`, or add it inside a set"
            )
        case .setTakesAxes:
            (
                "\(nodeID) is a variants set, whose `reusable` is its axes",
                "write them as `common.reusable={\"size\":[\"small\",\"large\"]}`, the first value the default"
            )
        case let .emptyAxis(axis):
            ("the axis `\(axis)` lists no values, and its first value is its default", "list at least one")
        case let .repeatedValue(axis, value):
            ("the axis `\(axis)` lists `\(value)` twice", "list each value once")
        case let .undeclared(setID, axis, value, declared):
            (
                "the variants set \(setID) does not declare \(axis)=\(value), so Pen would ignore it; it declares "
                    + declaredList(declared),
                "ask for a declared value, or add it to the set first with `set \(setID) common.reusable=…`"
            )
        case let .refNotASet(targetID):
            (
                "\(nodeID) names a variant, but \(targetID) is not a variants set, so it would be ignored",
                "leave `variant` off, or point `kind.ref` at a variants set"
            )
        case let .refToVariant(setID):
            (
                "\(nodeID) is a ref to a variant, which draws that variant's own values and ignores `variant`",
                "point `kind.ref` at the set \(setID)"
            )
        }
    }

    /// A set's axes as a message lists them, axes in name order.
    static func declaredList(_ declared: [String: [String]]) -> String {
        guard !declared.isEmpty else { return "no axes" }
        return declared.keys.sorted()
            .map { "\($0): \((declared[$0] ?? []).joined(separator: ", "))" }
            .joined(separator: "; ")
    }
}
