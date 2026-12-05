//
//  SwiftUIVariantSetView.swift
//  Woodcase
//

/// A Pen 2.0 variants set as the SwiftUI emitter writes it: one view struct that takes a
/// nested enum per parameter axis and draws the resting variant Pen would, each with its own
/// state faces.
///
/// The analysis (``VariantSetDefinition``) decides what the set is; this decides the Swift
/// names and the `switch` that dispatches among the variants.
struct SwiftUIVariantSetView: Friendly {
    /// A parameter axis as a nested enum and a stored property.
    struct Parameter: Friendly {
        /// One value of the axis, as an enum case.
        struct Option: Friendly {
            /// The value as the set spells it.
            var value: String

            /// The case: `large`.
            var name: String
        }

        /// The axis as the analysis reads it.
        var axis: VariantParameter

        /// The property and init parameter: `size`.
        var name: String

        /// The nested enum's name: `Size`.
        var enumName: String

        /// The axis's values with the case each is, in the axis's order.
        var options: [Option]

        /// The case that spells `value`, or `nil` when the axis has no such value.
        func caseName(of value: String) -> String? {
            options.first { $0.value == value }?.name
        }
    }

    /// One resting variant: what it asks, what its views are called and the control that
    /// draws its states.
    struct Variant: Friendly {
        /// The variant as the analysis reads it, with its state faces' trees.
        var resting: RestingVariant

        /// What its properties and style are called (`large`, `LargeStyle`).
        var names: SwiftUIFaceNames

        /// The control its states become, or `nil` when it has neither a role nor states.
        var control: SwiftUIControl?

        /// What a preview and the catalog call the variant: the values it asks, in the
        /// parameters' order, `warn m`; `nil` for a variant that asks nothing.
        var label: String?

        /// The property the dispatch draws: its control's body, or its face alone.
        var drawn: String {
            control == nil ? names.face : names.prefix + "Body"
        }
    }

    /// One `case` of the body's `switch`.
    struct Case: Friendly {
        /// The patterns, one per switched parameter: `.warn`, or `_` for an axis the variant
        /// leaves out; empty for the case that matches everything.
        var patterns: [String]

        /// The variant it draws.
        var variant: Variant
    }

    /// The parameter axes, in the analysis's order.
    var parameters: [Parameter]

    /// The resting variants, in dispatch order.
    var variants: [Variant]

    /// The merged control: what the view's members and enum of caller-set states are.
    var control: SwiftUIControl?

    /// The set `component` is, written as one view; `nil` when it is no set.
    init?(_ component: SwiftUIComponent) {
        guard let set = component.definition.variantSet else { return nil }
        let role = component.definition.role
        let control = SwiftUIControl(component.definition)
        self.control = control
        var taken = Set(component.props.map(\.name)).union(control?.memberNames ?? [])
        taken.insert("body")
        var enumNames: Set<String> = [component.typeName]
        if let control, !control.cases.isEmpty {
            enumNames.insert(control.enumName)
        }
        var parameters: [Parameter] = []
        for axis in set.parameters {
            var name = SwiftUIProp.identifier(axis.name)
            while taken.contains(name) {
                name += "Option"
            }
            taken.insert(name)
            var enumName = CodeGenName.typeName(axis.name)
            if enumName.isEmpty || enumName.first?.isNumber == true {
                enumName = "Axis" + enumName
            }
            enumName = CodeGenName.numbered(enumName) { enumNames.contains($0) }
            enumNames.insert(enumName)
            var seen: Set<String> = []
            let options = axis.values.compactMap { value -> Parameter.Option? in
                let name = SwiftUIProp.identifier(value)
                return seen.insert(name).inserted ? Parameter.Option(value: value, name: name) : nil
            }
            parameters.append(Parameter(axis: axis, name: name, enumName: enumName, options: options))
        }
        self.parameters = parameters

        var prefixes: Set<String> = []
        variants = set.variants.map { resting in
            let values = set.parameters.compactMap { resting.asks[$0.name] }
            let prefix = CodeGenName.numbered(Self.camel(values.isEmpty ? ["any"] : values)) {
                prefixes.contains($0) || taken.contains($0 + "Face")
            }
            prefixes.insert(prefix)
            return Variant(
                resting: resting, names: SwiftUIFaceNames(prefix: prefix),
                control: SwiftUIControl(role: role, states: resting.states),
                label: values.isEmpty ? nil : values.joined(separator: " ")
            )
        }
    }

    /// `words` joined as a lower-camel-case identifier: `["warn", "m"]` is `warnM`.
    private static func camel(_ words: [String]) -> String {
        let name = words.map { SwiftUIProp.identifier($0).filter { $0 != "`" } }.enumerated().map { index, word in
            index == 0 ? word : word.prefix(1).uppercased() + word.dropFirst()
        }.joined()
        return name.isEmpty ? "variant" : name
    }

    // MARK: - Dispatch

    /// The parameters some variant asks a value of: what the body switches on.
    var switched: [Parameter] {
        parameters.filter { parameter in variants.contains { $0.resting.asks[parameter.axis.name] != nil } }
    }

    /// The `switch`'s cases in dispatch order — the first variant whose values the request
    /// meets draws — and whether a `default` draws the first variant for the requests none
    /// meets (Pen's own fallback).
    ///
    /// A variant that no request reaches is left out, so that the `switch` has no case Swift
    /// would warn is already handled; a `default` is written only where a request is left
    /// over, so Swift has no `default` to warn is never executed.
    var dispatch: (cases: [Case], fallsBack: Bool) {
        let switched = switched
        var requests: [[String]] = [[]]
        for parameter in switched {
            requests = requests.flatMap { request in parameter.options.map { request + [$0.value] } }
        }
        func meets(_ variant: Variant, _ request: [String]) -> Bool {
            zip(switched, request).allSatisfy { parameter, value in
                variant.resting.asks[parameter.axis.name].map { $0 == value } ?? true
            }
        }
        var reached: Set<Int> = []
        var fallsBack = false
        for request in requests {
            if let index = variants.firstIndex(where: { meets($0, request) }) {
                reached.insert(index)
            } else {
                fallsBack = true
            }
        }
        var cases: [Case] = []
        for (index, variant) in variants.enumerated() where reached.contains(index) {
            let patterns = switched.map { parameter in
                variant.resting.asks[parameter.axis.name].flatMap(parameter.caseName(of:)).map { ".\($0)" } ?? "_"
            }
            let matchesAll = patterns.allSatisfy { $0 == "_" }
            cases.append(Case(patterns: matchesAll ? [] : patterns, variant: variant))
            if matchesAll {
                return (cases, false)
            }
        }
        return (cases, fallsBack)
    }

    // MARK: - Calls

    /// The arguments of a call that draws `variant`, for the parameters it asks a value of
    /// other than the default: `size: .large`, in the parameters' order.
    func arguments(drawing variant: Variant) -> [String] {
        parameters.compactMap { parameter in
            argument(parameter, value: variant.resting.asks[parameter.axis.name])
        }
    }

    /// The argument that gives `parameter` `value`, or `nil` when `value` is the default or
    /// not a value of the axis.
    func argument(_ parameter: Parameter, value: String?) -> String? {
        guard let value, value != parameter.axis.defaultValue, let name = parameter.caseName(of: value) else { return nil }
        return "\(parameter.name): .\(name)"
    }
}
