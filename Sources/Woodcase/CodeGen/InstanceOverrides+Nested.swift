//
//  InstanceOverrides+Nested.swift
//  Woodcase
//

extension InstanceOverrides {
    /// The properties an override of a node inside a nested instance changes, judged against
    /// the node it names in the nested component.
    ///
    /// `path` is Pen's ID path for the override (`<refID>/<innerID>`: an id per `ref` crossed,
    /// then the node's own). The node is the one the path reaches in the component the
    /// outer `ref` names — the variant it draws, for a set — with the overrides the
    /// instances along the path already apply to it, innermost first. The rules are those of
    /// a direct descendant: a property that patches the node to what it already is changes
    /// nothing, and so does an `x` or `y` on a node its parent lays out.
    ///
    /// - Parameters:
    ///   - override: The override written under the ID path.
    ///   - path: The ID path, split at its separators.
    ///   - root: The component's tree, which holds the first `ref`.
    ///   - nested: The document's components.
    /// - Returns: The properties that change the node, or `nil` when the path reaches no node
    ///   (or the override replaces it whole), which only an inlined copy can draw.
    static func changedProperties(
        of override: PenDescendantOverride, at path: [String], in root: PenNode, entering nested: NestedComponents
    ) -> [String]? {
        guard path.count >= 2, !override.isObjectReplacement else { return nil }
        var tree = root
        var refs: [PenNode.RefData] = []
        for id in path.dropLast() {
            guard let (node, _) = placedNodes(in: tree)[id], case let .ref(data) = node.kind,
                  let entry = nested.entry(for: data)
            else { return nil }
            refs.append(data)
            tree = entry.root
        }
        guard let (node, inFlow) = placedNodes(in: tree)[path[path.count - 1]] else { return nil }
        // Each instance along the way applies its own override of the node first; the outer wins.
        var drawn = node
        for index in refs.indices.reversed() {
            let key = path[(index + 1)...].joined(separator: "/")
            if let own = refs[index].descendants?[key], !own.isObjectReplacement {
                drawn = PenNodePatcher.patchNode(drawn, with: own.properties)
            }
        }
        return override.properties.keys.sorted().filter { key in
            override.properties[key].map { !isNoOp(key, $0, on: drawn, inFlow: inFlow) } ?? false
        }
    }
}
