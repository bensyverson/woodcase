//
//  VariantParameter.swift
//  Woodcase
//

/// One axis of a variants set that code generation turns into a typed parameter: a
/// SwiftUI enum, a React string-literal union.
///
/// Every axis of a set is a parameter except its ``VariantStateAxis``.
public struct VariantParameter: Friendly {
    /// Creates a parameter.
    public init(name: String, values: [String]) {
        self.name = name
        self.values = values
    }

    /// The axis name as the set declares it (`size`).
    public var name: String

    /// The axis's values as the set declares them, the first the default.
    public var values: [String]

    /// The value a call gets by writing nothing: the first.
    public var defaultValue: String {
        values.first ?? ""
    }
}
