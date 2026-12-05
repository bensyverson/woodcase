//
//  ReactEmitter+Frame.swift
//  Woodcase
//

extension ReactEmitter {
    // MARK: - Frame

    static func emitFrame(
        _ node: PenNode,
        data: PenNode.FrameData,
        component: ComponentDefinition,
        indent: Int,
        ctx: EmitContext,
        isRoot: Bool,
        parentLayout: PenLayoutDirection? = nil
    ) -> [ReactEmitStep] {
        let pad = String(repeating: " ", count: indent)

        // Build className
        let isNoneLayout = data.layout == .some(.none)
        var classes: [String] = isNoneLayout ? ["relative"] : ["flex"]
        let slot = isRoot ? nil : ctx.slot(framedBy: node.id)

        if !isNoneLayout {
            // Check if any child has absolute positioning → add relative. A slot's content
            // comes from its caller, and may place a child absolutely too.
            let hasAbsoluteChild = (data.children ?? []).contains { $0.common.layoutPosition == .absolute }
            if hasAbsoluteChild || slot != nil {
                classes.append("relative")
            }
            // Frame default layout is horizontal (matching pen format spec and PenLayoutEngine)
            switch data.layout {
            case .vertical: classes.append("flex-col")
            case .horizontal, nil: break // flex-row is CSS default; frame default is horizontal
            case .some(.none): break // handled above
            }
        }

        if let alignItems = data.alignItems {
            switch alignItems {
            case .center: classes.append("items-center")
            case .end: classes.append("items-end")
            case .start: break // default
            }
        }

        if let justifyContent = data.justifyContent {
            switch justifyContent {
            case .center: classes.append("justify-center")
            case .end: classes.append("justify-end")
            case .spaceBetween: classes.append("justify-between")
            case .spaceAround: classes.append("justify-around")
            case .start: break
            }
        }

        if let gap = data.gap, let gapValue = gap.literalValue {
            classes.append(tailwindGap(gapValue))
        }

        let hasChildren = !(data.children ?? []).isEmpty
        let strokeBox = FillBox(width: data.width, height: data.height)
        let dashedOverlay = dashedStrokeOverlay(node, stroke: data, box: strokeBox, beneathChildren: hasChildren, ctx: ctx)
        let overlay = dashedOverlay ?? strokeOverlay(
            data, shape: .box(data.cornerRadius), beneathChildren: hasChildren, box: strokeBox, ctx: ctx
        )
        let shadowLayers = layersShadows(node)
            ? shadowLayerStyles(data.effects, borderRadius: data.cornerRadius.flatMap(emitCornerRadius), stroke: data) : nil
        let fill = frameFill(node, data: data, component: component, beneathChildren: hasChildren, ctx: ctx)
        if overlay != nil || shadowLayers != nil || !fill.layers.isEmpty, !classes.contains("relative") {
            classes.append("relative")
        }

        let classString = classes.joined(separator: " ")

        // Build style object
        var styles: [(String, String)] = []

        // Width
        let placement = ctx.placement(for: node.common)
        if let cssWidth = emitFrameSizing(
            data.width, axis: .width, of: data, placement: placement, parentLayout: parentLayout, isRoot: isRoot
        ) {
            styles.append(("width", cssWidth))
        }

        // Height
        if case .fillContainer = data.height, parentLayout == .vertical, placement == .flow {
            // In a column, fill_container height means "fill remaining space" —
            // use flex: 1 + minHeight: 0 so the element sizes correctly within
            // the parent. The parent's clip property handles overflow clipping.
            styles.append(("flex", "1"))
            styles.append(("minHeight", "0"))
        } else if let cssHeight = emitFrameSizing(
            data.height, axis: .height, of: data, placement: placement, parentLayout: parentLayout, isRoot: isRoot
        ) {
            styles.append(("height", cssHeight))
        }

        // Fill: the frame's background, or an image prop's image when one targets it
        styles.append(contentsOf: fill.styles)

        // Corner radius
        if let cornerRadius = data.cornerRadius, let cr = emitCornerRadius(cornerRadius) {
            styles.append(("borderRadius", cr))
        }

        // Padding
        if let padding = data.padding, let pad = emitPadding(padding) {
            styles.append(("padding", pad))
        }

        // Gap (variable)
        if let gap = data.gap, gap.variableName != nil {
            styles.append(("gap", emitPenValue(gap)))
        }

        // Clip
        if case .literal(true) = data.clip {
            styles.append(("overflow", "\"hidden\""))
        }

        // Absolute positioning
        if node.common.layoutPosition == .absolute {
            styles.append(("position", "\"absolute\""))
            if let x = node.common.x {
                styles.append(("left", emitPenValue(x)))
            }
            if let y = node.common.y {
                styles.append(("top", emitPenValue(y)))
            }
        }

        // Stroke + Effects (merged to combine boxShadow values)
        styles.append(contentsOf: emitStrokeAndEffects(
            stroke: data, strokeDrawnByOverlay: dashedOverlay != nil, effects: data.effects,
            showsBackdrop: paintsBox(data.fills), layered: shadowLayers != nil,
            caster: shadowCaster(node)
        ))
        let layersOverFill = liftingInsetShadows(&styles, over: fill.layers, beneathChildren: hasChildren)

        // Flex-shrink for fixed-size children
        styles.append(contentsOf: emitFlexShrink(
            node, isRoot: isRoot,
            hasFixedWidth: data.width?.fixedValue != nil,
            hasFixedHeight: data.height?.fixedValue != nil,
            parentLayout: parentLayout
        ))

        // Common: transforms, opacity, enabled, blendMode
        styles.append(contentsOf: emitCommonStyles(node.common, blendMode: node.blendMode, pivot: ctx.transformPivot(for: node.common)))
        styles.append(contentsOf: turnedSlotStyles(node, width: data.width, height: data.height, isRoot: isRoot, ctx: ctx))

        // Isolation keeps a stroke overlay's and a fill layer's negative z-index above the
        // frame's background, and a childless frame's blended paints within it.
        if (overlay != nil || !layersOverFill.isEmpty) && hasChildren || isolatesPaints(node, hasChildren: hasChildren) {
            styles.append(("isolation", "\"isolate\""))
        }

        // var() substitution for state-affected properties
        substituteStateVars(&styles, pivot: ctx.transformPivot(for: node.common), ctx: ctx)

        // Resolve semantic tag + extra attributes for root elements
        let tag: String
        var extraAttrs: [String] = []
        if isRoot, let role = component.role {
            switch role {
            case .button:
                tag = "button"
                extraAttrs.append("type=\"button\"")
            case .link:
                tag = "a"
            case .toggle:
                tag = "button"
                extraAttrs.append("role=\"switch\"")
                extraAttrs.append("aria-checked={checked}")
            case .tabBar:
                tag = "nav"
                extraAttrs.append("role=\"tablist\"")
            case .textInput, .select:
                tag = "div"
            }

            // Role-derived attributes — only emit disabled on elements that support it
            if role.knownStates.contains("disabled"), tag == "button" {
                extraAttrs.append("disabled={disabled}")
            }
            if role == .link {
                extraAttrs.append("href={href}")
            }

            // Toggle: wire checked prop to data attributes for state CSS.
            // Only emit for designer-override states that produce actual CSS rules.
            if role == .toggle {
                for state in component.states where !state.isStructural && state.source != .smartDefault {
                    if case let .attribute(name, _) = state.trigger {
                        let isOffState = state.name == "off"
                        let condition = isOffState
                            ? "!checked ? \"true\" : undefined"
                            : "checked ? \"true\" : undefined"
                        extraAttrs.append("data-\(name)={\(condition)}")
                    }
                }
            }
        } else {
            tag = "div"
        }
        let attrString = extraAttrs.isEmpty ? "" : " " + extraAttrs.joined(separator: " ")

        // Emit element
        if isRoot {
            // Prepend stateClassName if present
            let fullClass: String = if let sc = ctx.stateClassName {
                "\(sc) \(classString)"
            } else {
                classString
            }
            ctx.lines.append("\(pad)<\(tag)\(attrString)")
            ctx.lines.append("\(pad)  className={cn(\"\(fullClass)\", className)}")
            ctx.lines.append("\(pad)  style={{")
            for (key, value) in styles {
                ctx.lines.append("\(pad)    \(key): \(value),")
            }
            ctx.lines.append("\(pad)    ...style,")
            ctx.lines.append("\(pad)  }}")
            ctx.lines.append("\(pad)>")
        } else if styles.isEmpty {
            ctx.lines.append("\(pad)<div className=\"\(classString)\">")
        } else {
            ctx.lines.append("\(pad)<div")
            ctx.lines.append("\(pad)  className=\"\(classString)\"")
            ctx.lines.append("\(pad)  style={{")
            for (key, value) in styles {
                ctx.lines.append("\(pad)    \(key): \(value),")
            }
            ctx.lines.append("\(pad)  }}")
            ctx.lines.append("\(pad)>")
        }

        if let shadowLayers {
            emitShadowLayers(shadowLayers, indent: indent + 2, ctx: ctx)
        }
        emitFillLayers(layersOverFill, indent: indent + 2, ctx: ctx)
        if let overlay {
            emitLayer(overlay, indent: indent + 2, ctx: ctx)
        }

        // Children, then the closing tag (root uses its semantic tag; non-root always div)
        let savedPlacement = ctx.childPlacement
        ctx.childPlacement = isNoneLayout ? .free : .flow
        let closingTag = isRoot ? tag : "div"
        let turnedFillSizes = TurnedFillSizes(container: data)
        var steps: [ReactEmitStep] = if let slot {
            slotSteps(slot, component: component, indent: indent, ctx: ctx, turnedFillSizes: turnedFillSizes)
        } else {
            childSteps(
                IgnoredTextFillShares.children(data.children ?? [], layout: data.layout),
                component: component, indent: indent, ctx: ctx,
                wrapped: isNoneLayout, parentLayout: data.layout
            ) { ctx.turnedFillSizes = turnedFillSizes }
        }
        steps.append(.then {
            ctx.lines.append("\(pad)</\(closingTag)>")
            ctx.childPlacement = savedPlacement
        })
        return steps
    }

    /// The steps that emit `children` of a container at `indent`, each with its node path
    /// set while it is emitted (for state var substitution) and `prepare` run first;
    /// `wrapped` places each in an absolutely positioned `div` at its `x`/`y`, as a free
    /// layout's children are.
    static func childSteps(
        _ children: [PenNode],
        component: ComponentDefinition,
        indent: Int,
        ctx: EmitContext,
        wrapped: Bool,
        parentLayout: PenLayoutDirection?,
        prepare: @escaping () -> Void = {}
    ) -> [ReactEmitStep] {
        let parentPath = ctx.currentNodePath
        let childPad = String(repeating: " ", count: indent + 2)
        var steps: [ReactEmitStep] = []
        for child in children {
            let childPath: String? = child.common.name.map { parentPath == "." ? $0 : "\(parentPath)/\($0)" }
            var opening: [String] = []
            var closing: [String] = []
            if wrapped {
                var posStyles = [("position", "\"absolute\"")]
                if let x = child.common.x {
                    posStyles.append(("left", emitPenValue(x)))
                }
                if let y = child.common.y {
                    posStyles.append(("top", emitPenValue(y)))
                }
                opening.append("\(childPad)<div")
                opening.append("\(childPad)  style={{")
                for (key, value) in posStyles {
                    opening.append("\(childPad)    \(key): \(value),")
                }
                opening.append("\(childPad)  }}")
                opening.append("\(childPad)>")
                closing.append("\(childPad)</div>")
            }
            steps.append(.then {
                prepare()
                if let childPath {
                    ctx.currentNodePath = childPath
                }
                ctx.lines.append(contentsOf: opening)
            })
            steps.append(.node(
                child, component: component, indent: indent + (wrapped ? 4 : 2), isRoot: false, parentLayout: parentLayout
            ))
            steps.append(.then {
                ctx.lines.append(contentsOf: closing)
                ctx.currentNodePath = parentPath
            })
        }
        return steps
    }

    // MARK: - Group

    /// Emits a `group`: a transparent container whose children are always
    /// positioned at their own explicit x/y (there is no group-level layout
    /// to opt into), so it only needs `relative` to anchor them — mirroring
    /// how ``emitFrame(_:data:component:indent:ctx:isRoot:parentLayout:)``
    /// handles a frame with `layout: "none"`.
    ///
    /// `isRoot` is accepted for call-site symmetry with the other `emit*`
    /// functions but unused: unlike a frame, a root group does not yet pick
    /// up the semantic tag, `className={cn(...)}`/`...style` prop-spreading,
    /// or role-derived attributes a component root gets.
    static func emitGroup(
        _ node: PenNode,
        data: PenNode.GroupData,
        component: ComponentDefinition,
        indent: Int,
        ctx: EmitContext,
        isRoot _: Bool
    ) -> [ReactEmitStep] {
        let pad = String(repeating: " ", count: indent)
        let classString = "relative"

        var styles: [(String, String)] = []

        // Absolute positioning
        if node.common.layoutPosition == .absolute {
            styles.append(("position", "\"absolute\""))
            if let x = node.common.x {
                styles.append(("left", emitPenValue(x)))
            }
            if let y = node.common.y {
                styles.append(("top", emitPenValue(y)))
            }
        }

        // Common: transforms, opacity, enabled, blendMode
        styles.append(contentsOf: emitCommonStyles(node.common, blendMode: node.blendMode, pivot: .anchor))

        // The group's shadows and blur over its content, an approximation of Pen's silhouette
        styles.append(contentsOf: filterEffectStyles(data.effects))

        if styles.isEmpty {
            ctx.lines.append("\(pad)<div className=\"\(classString)\">")
        } else {
            ctx.lines.append("\(pad)<div")
            ctx.lines.append("\(pad)  className=\"\(classString)\"")
            ctx.lines.append("\(pad)  style={{")
            for (key, value) in styles {
                ctx.lines.append("\(pad)    \(key): \(value),")
            }
            ctx.lines.append("\(pad)  }}")
            ctx.lines.append("\(pad)>")
        }

        // Children are always free-positioned (absolute), like a frame with layout: none.
        let savedPlacement = ctx.childPlacement
        ctx.childPlacement = .free
        var steps = childSteps(
            data.children ?? [], component: component, indent: indent, ctx: ctx, wrapped: true, parentLayout: nil
        )
        steps.append(.then {
            ctx.lines.append("\(pad)</div>")
            ctx.childPlacement = savedPlacement
        })
        return steps
    }
}
