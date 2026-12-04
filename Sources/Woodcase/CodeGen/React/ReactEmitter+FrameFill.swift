//
//  ReactEmitter+FrameFill.swift
//  Woodcase
//

extension ReactEmitter {
    /// A frame's paint: the background declarations on the frame itself, and the layers
    /// over them that draw what a background cannot (``PaintSplit``).
    struct FrameFill: Friendly {
        /// The frame's own background, as ``FillLayer/Declaration``s.
        var background: [FillLayer.Declaration]
        /// The layers over the background, bottom first.
        var layers: [FillLayer]

        /// The background as the `(property, value)` pairs the emitter writes.
        var styles: [(String, String)] {
            background.map { ($0.property, $0.value) }
        }
    }

    /// The paint of `node`, a frame: its fills, or — when an image prop targets it — the
    /// prop's image placed by the first fill's mode and crop.
    ///
    /// - Parameters:
    ///   - node: The frame.
    ///   - data: Its data.
    ///   - component: The component being emitted, whose props may target the frame.
    ///   - beneathChildren: Whether layers must paint under the frame's children.
    ///   - ctx: The emission context.
    static func frameFill(
        _ node: PenNode,
        data: PenNode.FrameData,
        component: ComponentDefinition,
        beneathChildren: Bool,
        ctx: EmitContext
    ) -> FrameFill {
        let box = FillBox(width: data.width, height: data.height)
        let imageProp = component.props.first { $0.type == .imageURL && $0.targetNodeID == node.id }
        if let imageProp, let fill = data.fills?.all.first, case .image = fill {
            return imageFill(fill, prop: imageProp, box: box, beneathChildren: beneathChildren, ctx: ctx)
        }
        let split = PaintSplit(data.fills)
        var styles: [(String, String)] = []
        if let background = split.backgroundFills {
            styles = emitFillStyles(background, box: box, ctx: ctx)
        }
        let layers = fillLayers(split.layered, box: box, beneathChildren: beneathChildren, ctx: ctx)
        if let imageProp {
            styles += imageOverStyles(imageProp)
        }
        return FrameFill(background: FillLayer(styles).declarations, layers: layers)
    }

    /// The frame's paint when an image prop replaces its image fill: the prop's image, in the
    /// fill's mode and crop.
    private static func imageFill(
        _ fill: PenFill, prop: PropDefinition, box: FillBox, beneathChildren: Bool, ctx: EmitContext
    ) -> FrameFill {
        guard !isCroppedImage(fill) else {
            let layers = fillLayers([fill], box: box, beneathChildren: beneathChildren, imageHref: "{\(prop.name)}", ctx: ctx)
            return FrameFill(background: [], layers: layers)
        }
        var styles = [("backgroundImage", "`url('${\(prop.name)}')`")]
        if case let .image(img) = fill {
            styles.append(("backgroundSize", "\"\(cssImageSize(img.placement))\""))
            styles.append(("backgroundPosition", "\"center\""))
            styles.append(("backgroundRepeat", "\"no-repeat\""))
        }
        return FrameFill(background: FillLayer(styles).declarations, layers: [])
    }

    /// The declarations that lay an image prop over a frame's own paint: nothing is drawn
    /// over it until the prop is set, and the image then covers the frame.
    private static func imageOverStyles(_ prop: PropDefinition) -> [(String, String)] {
        [
            ("backgroundImage", "\(prop.name) ? `url('${\(prop.name)}')` : undefined"),
            ("backgroundSize", "\"cover\""),
            ("backgroundPosition", "\"center\""),
            ("backgroundRepeat", "\"no-repeat\""),
        ]
    }
}
