//
//  ReactEmitter+VariantSetFile.swift
//  Woodcase
//

extension ReactEmitter {
    /// A variants set's `.tsx`: the props interface, a render function per resting variant,
    /// and the exported component that dispatches to them.
    ///
    /// The set's problems (a variant no request reaches, a prop that resolves nowhere) are
    /// reported as warnings.
    ///
    /// - Parameters:
    ///   - plan: The set, planned.
    ///   - ctx: The file's context, which the render functions are emitted into.
    /// - Returns: The file's lines up to the imports, which the caller assembles.
    static func emitVariantSet(_ plan: ReactVariantPlan, ctx: EmitContext) -> [String] {
        for problem in plan.definition.problems {
            ctx.diagnostics?.warn(problem.message, stage: .codeGen, nodeID: problem.nodeID)
        }

        var interfaceLines: [String] = []
        emitInterface(plan.interfaceComponent, slots: plan.slots, variantParameters: plan.parameterLines, into: &interfaceLines)

        guard !plan.renderables.isEmpty else {
            ctx.lines.append("export function \(plan.set.name)(_: \(plan.set.name)Props) {")
            ctx.lines.append("  return null;")
            ctx.lines.append("}")
            return interfaceLines
        }

        for renderable in plan.renderables {
            let component = renderable.component
            ctx.stateAffectedProps = StateEmitter.stateAffectedProperties(for: component)
            ctx.stateClassName = component.states.isEmpty ? nil : StateEmitter.cssClassName(for: component.name)
            ctx.slots = ReactSlot.slots(of: component, reserving: plan.reservedNames)
            emitFunction(
                component, theme: ctx.theme, ctx: ctx, propsType: "\(plan.set.name)Props", exported: plan.isSingle
            )
            if !plan.isSingle {
                ctx.lines.append("")
            }
        }
        ctx.stateAffectedProps = [:]
        ctx.stateClassName = nil
        ctx.slots = []

        if !plan.isSingle {
            emitDispatch(plan, ctx: ctx)
        }
        return interfaceLines
    }

    /// The exported component of a set with several resting variants: it takes a prop per
    /// parameter axis, defaulting to the axis's first value, and returns the first variant
    /// whose values the props meet, as Pen's matching does — a variant that leaves an axis
    /// out meets any value — or, when none does, the first variant.
    private static func emitDispatch(_ plan: ReactVariantPlan, ctx: EmitContext) {
        let name = plan.set.name
        ctx.lines.append("export function \(name)({")
        for parameter in plan.definition.parameters {
            guard let identifier = plan.axisNames[parameter.name] else { continue }
            ctx.lines.append("  \(identifier) = \(jsStringLiteral(parameter.defaultValue)),")
        }
        ctx.lines.append("  ...props")
        ctx.lines.append("}: \(name)Props) {")
        var meetsEveryRequest = false
        for renderable in plan.renderables {
            let render = "<\(renderable.component.name) {...props} />"
            let conditions = plan.definition.parameters.compactMap { parameter -> String? in
                guard let value = renderable.asks[parameter.name], let identifier = plan.axisNames[parameter.name] else { return nil }
                return "\(identifier) === \(jsStringLiteral(value))"
            }
            if conditions.isEmpty {
                // Nothing after it is reached.
                ctx.lines.append("  return \(render);")
                meetsEveryRequest = true
                break
            }
            ctx.lines.append("  if (\(conditions.joined(separator: " && "))) return \(render);")
        }
        if !meetsEveryRequest, let first = plan.renderables.first {
            ctx.lines.append("  return <\(first.component.name) {...props} />;")
        }
        ctx.lines.append("}")
    }

    /// `text` as a double-quoted string literal in TypeScript, for a designer's axis values.
    static func jsStringLiteral(_ text: String) -> String {
        var literal = "\""
        for character in text.unicodeScalars {
            switch character {
            case "\\": literal += "\\\\"
            case "\"": literal += "\\\""
            case "\n": literal += "\\n"
            case "\r": literal += "\\r"
            case "\u{2028}": literal += "\\u2028"
            case "\u{2029}": literal += "\\u2029"
            default: literal.unicodeScalars.append(character)
            }
        }
        return literal + "\""
    }
}
