//
//  ReactEmitter+Ref.swift
//  Woodcase
//

extension ReactEmitter {
    // MARK: - Ref

    /// An instance: a call to its component — `<Card title="Revenue" />`, with a prop per
    /// slot the instance fills (``ReactSlot``) — or, when it overrides what no prop
    /// carries, or its own metadata changes how the component's root draws
    /// (``InstanceOverrides/drawnRootKeys(of:on:)``), the component inlined with a warning.
    ///
    /// - Parameters:
    ///   - node: The `ref` node.
    ///   - data: Its payload.
    ///   - enclosing: The component (or a page's stand-in) whose markup the instance is part
    ///     of, which a slot fill's content is drawn in.
    ///   - indent: Its indentation, in spaces.
    ///   - ctx: The file's context.
    /// - Returns: The steps left: a fill's content, or the inlined tree.
    static func emitRef(
        _ node: PenNode,
        data: PenNode.RefData,
        component enclosing: ComponentDefinition,
        indent: Int,
        ctx: EmitContext,
        isRoot _: Bool
    ) -> [ReactEmitStep] {
        let pad = String(repeating: " ", count: indent)

        // TabBar variant ref resolution: a call pinning the state, when it draws the instance
        if let mapping = ctx.variantToState[data.ref] {
            var callStyles: [(String, String)] = []
            if let base = ctx.componentRegistry.values.first(where: { $0.name == mapping.componentName }),
               let variant = base.states.first(where: { $0.name == mapping.stateName })?.variantNode
            {
                // The variant's overrides name its own tree, which no prop of the component reads.
                var measured = base
                measured.sourceNode = variant
                measured.props = []
                let overrides = InstanceOverrides(of: data, metadata: node.common.metadata, against: measured)
                if !overrides.unmapped.isEmpty || ![overrides.rootWidth, overrides.rootHeight].allSatisfy(callCarries) {
                    return emitInlinedRef(
                        node, data: data, component: measured,
                        componentName: mapping.componentName, indent: indent, ctx: ctx
                    )
                }
                // A root that fills its parent is the call's to carry, as a plain call carries root
                // sizing: the component's own root is fixed, so only a style lets it fill.
                callStyles = emitRootOverrideStyles(data.rootOverrides).filter { key, _ in
                    (key == "width" && overrides.rootWidth != nil) || (key == "height" && overrides.rootHeight != nil)
                }
            }
            ctx.componentRefs.insert(mapping.componentName)
            if callStyles.isEmpty {
                ctx.lines.append("\(pad)<\(mapping.componentName) selected=\"\(mapping.stateName)\" />")
            } else {
                ctx.lines.append("\(pad)<\(mapping.componentName) selected=\"\(mapping.stateName)\"")
                ctx.lines.append("\(pad)  style={{")
                for (key, value) in callStyles {
                    ctx.lines.append("\(pad)    \(key): \(value),")
                }
                ctx.lines.append("\(pad)  }}")
                ctx.lines.append("\(pad)/>")
            }
            return []
        }

        let component = ctx.componentRegistry[data.ref]
        if let set = component, set.isVariantSet {
            return emitVariantSetRef(node, data: data, set: set, enclosing: enclosing, indent: indent, ctx: ctx)
        }
        let componentName: String = if let component {
            component.name
        } else {
            CodeGenName.typeName(node.common.name ?? data.ref)
        }

        if component == nil, let steps = emitDrawnVariant(node, data: data, enclosing: enclosing, indent: indent, ctx: ctx) {
            return steps
        }

        let use = instanceUse(of: node, data: data, component: component, entering: ctx.nested)
        if use.drawsAnew, let component {
            warnDroppedForwards(of: node, in: enclosing, ctx: ctx)
            return emitInlinedRef(
                node, data: data, component: component,
                componentName: componentName, indent: indent, ctx: ctx
            )
        } else {
            // Track this component reference so an import is generated
            if component != nil {
                ctx.componentRefs.insert(componentName)
            }
            let call = ComponentCall(name: componentName, component: component, slots: use.slots, fills: use.fills, refID: node.id)
            return emitComponentRef(data: data, call: call, enclosing: enclosing, indent: indent, ctx: ctx)
        }
    }

    /// Warns that the enclosing component's props forwarding into `node` reach nothing, because
    /// the instance is inlined and no call is left to pass them on.
    static func warnDroppedForwards(of node: PenNode, in enclosing: ComponentDefinition, ctx: EmitContext) {
        let dropped = enclosing.props.filter { $0.forward?.refID == node.id }.map(\.name)
        guard !dropped.isEmpty else { return }
        ctx.diagnostics?.add(PenDiagnostic(
            severity: ctx.options.strict ? .error : .warning,
            stage: .codeGen,
            message: "Inlined the instance '\(node.common.name ?? node.id)', so the props \(dropped.joined(separator: ", ")) reach nothing: the call that would pass them on was refused",
            nodeID: node.id
        ))
    }

    /// Whether a call to a component draws an instance's root `sizing`: none, or filling
    /// the parent, which the root's own placement already does.
    private static func callCarries(_ sizing: PenSizing?) -> Bool {
        guard let sizing else { return true }
        if case .fillContainer = sizing {
            return true
        }
        return false
    }

    /// An instance of a variants set, or of a variant, drawn as the variant it asks for
    /// (``ReactRefTargets``), as it is when the module declares no component for the set to call.
    /// Under a comment naming the set, with a warning.
    ///
    /// - Returns: The steps that draw the variant, or `nil` when the instance names no node
    ///   or places itself, which stays a call to a name no file holds.
    static func emitDrawnVariant(
        _ node: PenNode,
        data: PenNode.RefData,
        enclosing: ComponentDefinition,
        indent: Int,
        ctx: EmitContext
    ) -> [ReactEmitStep]? {
        guard let prepared = ctx.refTargets.prepare(node, data: data, chain: ctx.inlineChain) else { return nil }
        let name = node.common.name ?? data.ref
        let pad = String(repeating: " ", count: indent)
        // A name is a designer's text: one holding `*/` would end the comment and write the rest as code.
        let commented = name.replacing("*/", with: "* /")
        ctx.lines.append("\(pad){/* Inlined from variants set: \(commented) */}")
        let severity: PenDiagnostic.Severity = ctx.options.strict ? .error : .warning
        ctx.diagnostics?.add(PenDiagnostic(
            severity: severity,
            stage: .codeGen,
            message: "Inlined the variant of '\(name)' the instance draws: the module declares no component for the variants set, so there is nothing to call",
            nodeID: node.id
        ))
        let entered = prepared.chainVisited.subtracting(ctx.inlineChain)
        ctx.inlineChain.formUnion(entered)
        return [
            .node(prepared.node, component: enclosing, indent: indent, isRoot: false, parentLayout: nil),
            .then { ctx.inlineChain.subtract(entered) },
        ]
    }

    /// How an instance uses its component: the slots a call would pass it, and whether a
    /// call can draw it at all.
    struct InstanceUse {
        /// The component's slots, in order.
        var slots: [ReactSlot]
        /// The instance's content for the slots it fills, by slot frame id.
        var fills: [String: [PenNode]]
        /// Whether the instance writes what no call carries, so the component is inlined.
        var drawsAnew: Bool
    }

    /// The instance's content for the slots it fills, by slot frame id.
    private static func slotFills(
        of node: PenNode, data: PenNode.RefData, component: ComponentDefinition?, slots: [ReactSlot]
    ) -> [String: [PenNode]] {
        guard let component, !slots.isEmpty else { return [:] }
        return InstanceOverrides(
            of: data, metadata: node.common.metadata, against: component, slots: Set(slots.map(\.frame.id))
        ).slotFills
    }

    /// Weighs an instance against its component.
    ///
    /// Apart from ``emitRef(_:data:component:indent:ctx:isRoot:)`` so that what it holds
    /// is off the stack while an inlined instance is drawn: a debug frame keeps a slot
    /// for every temporary, and an emit runs on a task's stack.
    static func instanceUse(
        of node: PenNode, data: PenNode.RefData, component: ComponentDefinition?, reserving reserved: Set<String> = [],
        entering nested: NestedComponents = .none
    ) -> InstanceUse {
        // The slots the instance fills, by slot frame id, which the call passes as props.
        let slots = component.map { ReactSlot.slots(of: $0, reserving: reserved) } ?? []
        let fills = slotFills(of: node, data: data, component: component, slots: slots)

        // Determine if any descendant overrides are unmapped (no corresponding prop)
        let hasUnmappedOverrides: Bool = if let descendants = data.descendants, let component {
            !unmappedKeys(overrides: descendants, in: component, fills: fills, entering: nested).isEmpty
        } else {
            false
        }

        // A dash, blend or other drawing key on the instance's root, which no call carries.
        let drawsRootAnew = component.map { !InstanceOverrides.drawnRootKeys(of: node.common.metadata, on: $0.sourceNode).isEmpty } ?? false

        return InstanceUse(slots: slots, fills: fills, drawsAnew: hasUnmappedOverrides || drawsRootAnew)
    }

    /// The call an instance makes: the component, and the content it passes its slots.
    struct ComponentCall {
        /// The component's name in the emitted code.
        var name: String
        /// The component, when the module declares it.
        var component: ComponentDefinition?
        /// The component's slots, in order.
        var slots: [ReactSlot]
        /// The instance's content for the slots it fills, by slot frame id.
        var fills: [String: [PenNode]]
        /// The props the call writes before the ones its overrides map to: a variants set's axes
        /// and the state it pins.
        var attributes: [String] = []
        /// The id of the `ref` node the call stands for, which the enclosing component's
        /// forwarding props (``PropForward``) name; `nil` where none can.
        var refID: String?
    }

    /// The descendant override keys a call cannot carry, sorted.
    ///
    /// A key is mapped when *any* prop reads that node, so a descendant several props
    /// share is mapped like any other — the ambiguity between them is a `lint` finding,
    /// not a reason to inline the whole component. A slot frame's key is mapped when it
    /// writes the slot's content (`fills`) and nothing else, which the slot's prop carries.
    /// A key that is an ID path into a nested instance and changes nothing there
    /// (``InstanceOverrides/changedProperties(of:at:in:entering:)``, the judgment SwiftUI
    /// makes) is mapped too: there is nothing for a call to carry.
    private static func unmappedKeys(
        overrides: [String: PenDescendantOverride],
        in component: ComponentDefinition,
        fills: [String: [PenNode]],
        entering nested: NestedComponents
    ) -> [String] {
        var unmapped: [String] = []
        let lookup = component.propsByNodeID
        let placed = InstanceOverrides.placedNodes(in: component.sourceNode)
        for (nodeID, override) in overrides {
            let path = nodeID.split(separator: NodeAddress.separator).map(String.init)
            let props = lookup[nodeID] ?? []
            if props.isEmpty {
                if path.count >= 2,
                   InstanceOverrides.changedProperties(of: override, at: path, in: component.sourceNode, entering: nested)?.isEmpty == true
                {
                    continue
                }
                let fillsOnly = fills[nodeID] != nil && Set(override.properties.keys) == [PenNodePatcher.childrenKey]
                if !fillsOnly {
                    unmapped.append(nodeID)
                }
                continue
            }
            // A prop names the key, and carries only the properties it reads: the rest must
            // change nothing, or the copy draws them (SwiftUI's judgment, ``InstanceOverrides``).
            guard !override.isObjectReplacement else {
                unmapped.append(nodeID)
                continue
            }
            let carried = Set(props.flatMap { InstanceOverrides.keys(for: $0.type) })
            let leaf: PenNode? = path.count >= 2 ? props.lazy.compactMap { $0.forward?.leaf }.first : placed[nodeID]?.node
            let leftover: [String]? = if path.count >= 2 {
                InstanceOverrides.changedProperties(of: override, at: path, in: component.sourceNode, entering: nested)
                    ?? (props.contains { $0.forward != nil } ? Array(override.properties.keys) : nil)
            } else if let (node, inFlow) = placed[nodeID] {
                override.properties.filter { !InstanceOverrides.isNoOp($0.key, $0.value, on: node, inFlow: inFlow) }.map(\.key)
            } else {
                nil
            }
            guard let leftover else {
                unmapped.append(nodeID)
                continue
            }
            for key in leftover where !(key == PenNodePatcher.childrenKey && fills[nodeID] != nil) {
                let isFill = key == InstanceOverrides.PropertyKey.fill
                if !carried.contains(key) || (isFill && (leaf.flatMap(InstanceOverrides.fillCount(of:)) ?? 0) > 1) {
                    unmapped.append(nodeID)
                    break
                }
            }
        }
        return unmapped.sorted()
    }

    /// Emit a component reference tag with mapped props, and a prop per slot the instance
    /// fills: its content in a fragment, or `null` for an empty fill, which shows nothing
    /// where leaving the prop out shows the slot's default content.
    ///
    /// ```tsx
    /// <Screen
    ///   list={
    ///     <>
    ///       <ItemB />
    ///     </>
    ///   }
    /// />
    /// ```
    ///
    /// - Returns: The steps that draw the fills' content and close the tag; empty when the
    ///   instance fills no slot and the tag is written whole.
    static func emitComponentRef(
        data: PenNode.RefData,
        call: ComponentCall,
        enclosing: ComponentDefinition,
        indent: Int,
        ctx: EmitContext
    ) -> [ReactEmitStep] {
        let pad = String(repeating: " ", count: indent)
        let componentName = call.name
        let component = call.component

        // Map descendant overrides to props
        var propAttrs: [String] = call.attributes
        if let descendants = data.descendants, let component {
            let mapped = PropMapper.map(overrides: descendants, to: component)
            for prop in mapped {
                propAttrs.append("\(prop.name)=\(jsxAttributeValue(prop.value))")
            }
        }

        // The enclosing component's props that forward into this instance are passed on, over
        // anything the overrides gave the same prop.
        for outer in enclosing.props {
            guard let forward = outer.forward, forward.refID == call.refID, forward.componentID == component?.id else { continue }
            propAttrs.removeAll { $0.hasPrefix("\(forward.propName)=") }
            propAttrs.append("\(forward.propName)={\(outer.name)}")
        }

        // Map root overrides to style prop
        var rootStyles = emitRootOverrideStyles(data.rootOverrides)

        // Component roots skip flexShrink in emitFlexShrink (isRoot == true),
        // so apply it here when the component's source root has fixed dimensions.
        if let component, case let .frame(frameData) = component.sourceNode.kind {
            let hasFixedWidth = frameData.width?.fixedValue != nil
            let hasFixedHeight = frameData.height?.fixedValue != nil
            if hasFixedWidth || hasFixedHeight {
                rootStyles.append(("flexShrink", "0"))
            }
        }

        let filled = call.slots.filter { call.fills[$0.frame.id] != nil }
        if !filled.isEmpty {
            ctx.lines.append("\(pad)<\(componentName)")
            for attribute in propAttrs {
                ctx.lines.append("\(pad)  \(attribute)")
            }
            var steps: [ReactEmitStep] = []
            for slot in filled {
                steps += slotFillSteps(slot, content: call.fills[slot.frame.id] ?? [], enclosing: enclosing, indent: indent, ctx: ctx)
            }
            steps.append(.then {
                if !rootStyles.isEmpty {
                    ctx.lines.append("\(pad)  style={{")
                    for (key, value) in rootStyles {
                        ctx.lines.append("\(pad)    \(key): \(value),")
                    }
                    ctx.lines.append("\(pad)  }}")
                }
                ctx.lines.append("\(pad)/>")
            })
            return steps
        }

        if rootStyles.isEmpty {
            let propsStr = propAttrs.isEmpty ? "" : " \(propAttrs.joined(separator: " "))"
            ctx.lines.append("\(pad)<\(componentName)\(propsStr) />")
        } else {
            let propsStr = propAttrs.isEmpty ? "" : " \(propAttrs.joined(separator: " "))"
            ctx.lines.append("\(pad)<\(componentName)\(propsStr)")
            ctx.lines.append("\(pad)  style={{")
            for (key, value) in rootStyles {
                ctx.lines.append("\(pad)    \(key): \(value),")
            }
            ctx.lines.append("\(pad)  }}")
            ctx.lines.append("\(pad)/>")
        }
        return []
    }

    /// Inline a component by cloning its source node and applying overrides; returns the
    /// steps that emit the tree and then report the inlining.
    static func emitInlinedRef(
        _ node: PenNode,
        data: PenNode.RefData,
        component: ComponentDefinition,
        componentName: String,
        reason: String? = nil,
        indent: Int,
        ctx: EmitContext
    ) -> [ReactEmitStep] {
        let pad = String(repeating: " ", count: indent)

        // Clone the component's source node
        var patched = component.sourceNode

        // Apply root overrides
        if let rootOverrides = data.rootOverrides, !rootOverrides.isEmpty {
            patched = PenNodePatcher.patchNode(patched, with: rootOverrides)
        }

        // The ref's own Woodcase keys, over the root's key by key.
        patched.common.metadata = PenMetadata.instanceRoot(of: patched.common.metadata, under: node.common.metadata)

        // Apply all descendant overrides
        if data.descendants != nil {
            patched = PenRefExpander.applyingDescendants(
                of: data, to: patched, component: component.sourceNode,
                registry: ctx.refTargets.registry, cache: .init(loops: ctx.refTargets.loops)
            )
        }

        // Emit comment indicating inlining
        ctx.lines.append("\(pad){/* Customized from: \(componentName) */}")

        // Build a dummy component (no props) for the inlined emission
        let dummyComp = ComponentDefinition(
            id: component.id,
            name: componentName,
            sourceNode: patched,
            props: [],
            actions: [],
            bindings: []
        )

        // Emit the patched node tree, then the diagnostic
        let severity: PenDiagnostic.Severity = ctx.options.strict ? .error : .warning
        let message = reason.map { "Inlined the variant of '\(componentName)' the instance draws: \($0)" }
            ?? inliningMessage(of: node, data: data, component: component, name: componentName, entering: ctx.nested)
        return [
            .node(patched, component: dummyComp, indent: indent, isRoot: false, parentLayout: nil),
            .then {
                ctx.diagnostics?.add(PenDiagnostic(
                    severity: severity,
                    stage: .codeGen,
                    message: message,
                    nodeID: node.id
                ))
            },
        ]
    }

    /// The warning for an instance drawn as the component inlined, naming the root keys and
    /// descendants no call carries.
    private static func inliningMessage(
        of node: PenNode, data: PenNode.RefData, component: ComponentDefinition, name: String,
        entering nested: NestedComponents
    ) -> String {
        let rootKeys = InstanceOverrides.drawnRootKeys(of: node.common.metadata, on: component.sourceNode)
            .map(\.rawValue)
        let fills = slotFills(of: node, data: data, component: component, slots: ReactSlot.slots(of: component, reserving: []))
        let descendants = data.descendants.map { unmappedKeys(overrides: $0, in: component, fills: fills, entering: nested) } ?? []
        let reasons = [("root", rootKeys), ("descendant", descendants)]
            .filter { !$0.1.isEmpty }
            .map { "unmapped \($0.0) overrides: \($0.1.joined(separator: ", "))" }
        return "Inlined component '\(name)' due to \(reasons.joined(separator: "; "))"
    }

    static func emitRootOverrideStyles(
        _ overrides: [String: AnyCodable]?
    ) -> [(String, String)] {
        guard let overrides else { return [] }
        var styles: [(String, String)] = []

        for (key, value) in overrides.sorted(by: { $0.key < $1.key }) {
            switch key {
            case "width", "height":
                if let css = emitAnyCodableSizing(value) {
                    styles.append((key, css))
                }
            case "cornerRadius":
                if let css = emitAnyCodableSizing(value) {
                    styles.append(("borderRadius", css))
                }
            case "fill":
                if case let .string(s) = value {
                    if s.hasPrefix("$") {
                        styles.append(("backgroundColor", "\"var(--\(s.dropFirst()))\""))
                    } else {
                        styles.append(("backgroundColor", "\"\(s)\""))
                    }
                }
            default:
                break
            }
        }

        return styles
    }

    static func emitAnyCodableSizing(_ value: AnyCodable) -> String? {
        switch value {
        case let .double(v):
            if v == v.rounded(), !v.isInfinite {
                return String(Int(v))
            }
            return String(v)
        case let .int(v):
            return String(v)
        case let .string(s):
            if s == "fill_container" {
                return "\"100%\""
            }
            if s == "fit_content" {
                return "\"fit-content\""
            }
            if s.hasPrefix("$") {
                return "\"var(--\(s.dropFirst()))\""
            }
            return "\"\(s)\""
        default:
            return nil
        }
    }
}
