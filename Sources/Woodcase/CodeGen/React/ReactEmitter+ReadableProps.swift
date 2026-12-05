//
//  ReactEmitter+ReadableProps.swift
//  Woodcase
//

extension ReactEmitter {
    /// `components` with only the props React's bodies can read.
    ///
    /// A prop is declared in a component's interface and read where its node is drawn, and
    /// React reads a text's content and a frame's image. It does not yet read an icon's
    /// glyph (an icon is an imported library component, so a name needs a map to one), a
    /// field the path picks with `@field` (a text's color beside its copy), or the root's
    /// paint (an instance's own `fill` is already the root's `style`). Left in, such a prop
    /// would count as carrying an override it silently drops; left out, the override is
    /// unmapped and the instance is inlined, which draws it.
    ///
    /// A variants set is judged variant by variant, against each variant's own tree.
    ///
    /// A prop that forwards into a nested instance (``PropForward``) is declined with the nested
    /// component's prop it forwards to: where that is left out, so is the forward.
    static func readableComponents(_ components: [ComponentDefinition]) -> [ComponentDefinition] {
        var readable: [ComponentDefinition] = components.map { component in
            if component.isVariantSet {
                return readableVariantSet(component)
            }
            var readable = component
            readable.props = readableProps(component.props, in: component.sourceNode)
            return readable
        }
        // Dropping a forward can strand the forwards that read it, so repeat until none changes.
        var changed = true
        while changed {
            changed = false
            for index in readable.indices {
                let kept = readable[index].props.filter { prop in
                    guard let forward = prop.forward else { return true }
                    return readable.first { $0.id == forward.componentID }?.props.contains { $0.name == forward.propName } == true
                }
                if kept.count != readable[index].props.count {
                    readable[index].props = kept
                    changed = true
                }
            }
        }
        return readable
    }

    /// The props of `props` that React reads in the tree `root`.
    private static func readableProps(_ props: [PropDefinition], in root: PenNode) -> [PropDefinition] {
        props.filter { prop in
            if prop.type == .icon {
                return false
            }
            guard let target = prop.targetNodeID else { return true }
            if prop.forward != nil {
                return true
            }
            return target != root.id && ComponentAnalyzer.resolveProp(prop.path, from: root).field == nil
        }
    }

    /// `set` with the props React reads in each of its variants, and as its own the props
    /// some variant reads.
    private static func readableVariantSet(_ set: ComponentDefinition) -> ComponentDefinition {
        guard var definition = set.variantSet else { return set }
        func readable(_ node: VariantNode) -> VariantNode {
            var node = node
            node.props = readableProps(node.props, in: node.sourceNode)
            return node
        }
        definition.members = definition.members.map(readable)
        definition.variants = definition.variants.map { variant in
            var variant = variant
            variant.node = readable(variant.node)
            variant.stateNodes = variant.stateNodes.mapValues(readable)
            return variant
        }
        let read = Set(definition.members.flatMap { $0.props.map(\.name) })
        var readableSet = set
        readableSet.props = set.props.filter { read.contains($0.name) }
        readableSet.variantSet = definition
        return readableSet
    }
}
