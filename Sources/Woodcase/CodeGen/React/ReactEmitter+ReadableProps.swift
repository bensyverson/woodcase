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
    static func readableComponents(_ components: [ComponentDefinition]) -> [ComponentDefinition] {
        components.map { component in
            var readable = component
            readable.props = component.props.filter { prop in
                if prop.type == .icon {
                    return false
                }
                guard let target = prop.targetNodeID else { return true }
                return target != component.sourceNode.id
                    && ComponentAnalyzer.resolveProp(prop.path, from: component.sourceNode).field == nil
            }
            return readable
        }
    }
}
