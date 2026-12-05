//
//  SwiftUIEmitter+VariantSetViews.swift
//  Woodcase
//

extension SwiftUIEmitter {
    /// The source of a variants set: one public view struct with a nested enum per parameter
    /// axis, a stored parameter for each, and a body that switches on them to the resting
    /// variant Pen would draw. Each variant draws as a component with states does
    /// (``emitControl(_:control:scope:diagnostics:)``): its frame is a private `…Face`, each
    /// state the designer drew for it another, and the control its role becomes wraps them,
    /// so hover and press react by themselves.
    ///
    /// ```swift
    /// public struct Chip: View {
    ///     public enum Size: String, CaseIterable, Sendable {
    ///         case regular
    ///         case large
    ///     }
    ///
    ///     public let size: Size
    ///
    ///     public var body: some View {
    ///         switch size {
    ///         case .regular:
    ///             regularBody
    ///         case .large:
    ///             largeBody
    ///         }
    ///     }
    ///     …
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - component: The set's component.
    ///   - view: The set as one view.
    ///   - scope: What the module declares.
    ///   - diagnostics: Receives the set's problems and anything left out of a variant.
    static func emitVariantSet(
        _ component: SwiftUIComponent, view: SwiftUIVariantSetView, scope: SwiftUIComponentScope,
        diagnostics: PenDiagnosticCollector?
    ) -> String {
        let definition = component.definition
        let type = component.typeName
        warn(component, diagnostics: diagnostics)
        for problem in definition.variantSet?.problems ?? [] {
            diagnostics?.warn("\(type): \(problem.message)", stage: .codeGen, nodeID: problem.nodeID)
        }
        if let control = view.control {
            warn(control, of: component, diagnostics: diagnostics)
        }
        for variant in view.variants {
            for state in variant.control?.skipped ?? [] {
                diagnostics?.warn(
                    "SwiftUI draws the \"\(state.name)\" state of \(type) as its smart default: "
                        + "drawing its frame would make a new TextField, which drops the focus",
                    stage: .codeGen, nodeID: definition.id
                )
            }
        }

        var emitter = SwiftUINodeEmitter(diagnostics: diagnostics)
        func draw(_ node: VariantNode, tree: PenNode, typing: Bool) -> SwiftUIViewCode {
            let inner = scope.drawing(component, variant: node)
            emitter.scope = typing ? inner.typing(in: tree) : inner
            return emitter.view(for: tree, in: .component) ?? SwiftUIViewCode(head: "EmptyView()")
        }
        let typing = view.control?.kind == .textField
        var blocks: [[String]] = []
        for variant in view.variants {
            let resting = variant.resting
            let face = draw(resting.node, tree: resting.node.sourceNode, typing: typing)
            let faces = (variant.control?.faces ?? []).map { entry -> (SwiftUIControl.Face, SwiftUIViewCode) in
                let node = resting.stateNodes[entry.state.name]
                    ?? VariantNode(id: entry.node.id, name: entry.node.common.name, sourceNode: entry.node, asks: [:], props: [])
                return (entry, draw(node, tree: entry.node, typing: typing))
            }
            let label = resting.node.name ?? resting.node.id
            var lines: [String] = []
            let radius = cornerRadius(of: resting.node.sourceNode)
            if let control = variant.control {
                lines += [
                    "    /// The \(SwiftUILiteral.string(label)) variant in each of its states.",
                    "    private var \(variant.drawn): some View {",
                ]
                lines += controlBody(control, cornerRadius: radius, names: variant.names)
                lines.append("    }")
                lines += faceLines(variant.names.face, doc: "The default state.", view: face)
            } else {
                lines += faceLines(variant.names.face, doc: "The \(SwiftUILiteral.string(label)) variant.", view: face)
                lines.removeFirst()
            }
            for (entry, drawn) in faces {
                let frame = SwiftUILiteral.string(entry.node.common.name ?? entry.node.id)
                let doc = "The \(SwiftUILiteral.string(entry.state.name)) state, as the \(frame) frame draws it."
                lines += faceLines(variant.names.stateFace(entry.property), doc: doc, view: drawn)
            }
            if let control = variant.control, control.kind.isStyled {
                lines.append("")
                lines += styleLines(control, type: type, cornerRadius: radius, names: variant.names)
            }
            blocks.append(lines)
        }

        let setLabel = definition.sourceNode.common.name ?? definition.id
        var lines = header(type, source: "the \(SwiftUILiteral.string(setLabel)) variants set")
        lines.append("public struct \(type): View {")
        lines += enumLines(view)
        lines += memberLines(component, view: view)
        lines.append("")
        if emitter.themeReads.count > 0 {
            lines += ["    @Environment(\\.penTheme) private var theme", ""]
        }
        lines.append("    public var body: some View {")
        lines += dispatchLines(view)
        lines.append("    }")
        for block in blocks {
            lines.append("")
            lines += block
        }
        lines += ["}", ""]
        for declaration in emitter.shapes.declarations {
            lines.append(contentsOf: declaration.lines + [""])
        }
        lines += previewLines(specimens(of: component), theme: scope.theme)
        return lines.joined(separator: "\n") + "\n"
    }

    /// The nested enums: the control's pick of a state, then one per parameter axis, each
    /// followed by a blank line.
    private static func enumLines(_ view: SwiftUIVariantSetView) -> [String] {
        var lines: [String] = []
        if let control = view.control, !control.enumLines.isEmpty {
            lines += control.enumLines + [""]
        }
        for parameter in view.parameters {
            lines += [
                "    /// The \(parameter.axis.name) the view is drawn in.",
                "    public enum \(parameter.enumName): String, CaseIterable, Sendable {",
            ]
            for option in parameter.options {
                let bare = option.name.filter { $0 != "`" }
                lines.append(bare == option.value ? "        case \(option.name)" : "        case \(option.name) = \(SwiftUILiteral.string(option.value))")
            }
            lines += ["    }", ""]
        }
        return lines
    }

    /// The stored members and the init: the props, then the parameter axes, then the
    /// control's members, so a call writes them in that order.
    private static func memberLines(_ component: SwiftUIComponent, view: SwiftUIVariantSetView) -> [String] {
        let members = view.control?.members ?? []
        let props = component.props
        var lines = props.map { "    public let \($0.name): \($0.swiftType)" }
        lines += view.parameters.map { "    public let \($0.name): \($0.enumName)" }
        lines += members.map { "    \($0.declaration)" }
        let parameters = props.map(\.parameter)
            + view.parameters.map { "\($0.name): \($0.enumName) = .\($0.caseName(of: $0.axis.defaultValue) ?? "")" }
            + members.compactMap(\.parameter)
        let assignments = props.map(\.assignment)
            + view.parameters.map { "        self.\($0.name) = \($0.name)" }
            + members.compactMap(\.assignment).map { "        \($0)" }
        lines.append("")
        guard !parameters.isEmpty else { return lines + ["    public init() {}"] }
        lines.append("    public init(\(parameters.joined(separator: ", "))) {")
        lines += assignments
        lines.append("    }")
        return lines
    }

    /// The body's content: the variant alone when nothing dispatches, else a `switch` on
    /// the parameters some variant asks a value of.
    private static func dispatchLines(_ view: SwiftUIVariantSetView) -> [String] {
        let (cases, fallsBack) = view.dispatch
        guard let first = view.variants.first else { return ["        EmptyView()"] }
        if cases.count == 1, cases[0].patterns.isEmpty {
            return ["        \(cases[0].variant.drawn)"]
        }
        let switched = view.switched.map(\.name)
        var lines = ["        switch \(switched.count == 1 ? switched[0] : "(" + switched.joined(separator: ", ") + ")") {"]
        for entry in cases {
            let pattern = entry.patterns.count == 1 ? entry.patterns[0] : "(" + entry.patterns.joined(separator: ", ") + ")"
            lines += [entry.patterns.isEmpty ? "        default:" : "        case \(pattern):", "            \(entry.variant.drawn)"]
        }
        if fallsBack {
            lines += ["        default:", "            \(first.drawn)"]
        }
        lines.append("        }")
        return lines
    }
}
