//
//  ComponentAnalyzer+VariantSets.swift
//  Woodcase
//

extension ComponentAnalyzer {
    /// A variants set read as one component (``VariantSetDefinition``).
    ///
    /// - Parameter node: The variants node, with its subtree.
    /// - Returns: The component, named by the set like any reusable node.
    static func buildVariantSet(for node: PenNode) -> ComponentDefinition {
        let matcher = ComponentVariantSet(node)
        let treeByID = Dictionary(PenNode.inDocumentOrder([node]).map { ($0.id, $0) }) { first, _ in first }
        var problems: [VariantSetProblem] = []

        // A variant no request can reach is left out.
        var live: [(member: ComponentVariantSet.Member, tree: PenNode)] = []
        for member in matcher.members {
            guard let tree = treeByID[member.id] else { continue }
            if let shadower = matcher.shadower(of: member.id) {
                problems.append(VariantSetProblem(
                    nodeID: member.id,
                    message: "variant \"\(tree.common.name ?? member.id)\" is never drawn: every request it meets is met first by \"\(shadower.id)\""
                ))
            } else {
                live.append((member, tree))
            }
        }

        let role = role(of: node) ?? live.first.flatMap { role(of: $0.tree) }
        let (parameters, stateAxis) = axes(of: matcher, role: role, problems: &problems, setID: node.id)

        let declared = declaredProps(of: node) ?? live.first.flatMap { declaredProps(of: $0.tree) } ?? []
        let props = typedProps(declared, in: live.map(\.tree), problems: &problems, setID: node.id)
        let typed = Dictionary(props.map { ($0.name, $0) }) { first, _ in first }

        let members: [VariantNode] = live.map { member, tree in
            VariantNode(
                id: member.id, name: tree.common.name, sourceNode: tree, asks: member.values,
                props: boundProps(declared, to: tree, typed: typed)
            )
        }
        let byID = Dictionary(members.map { ($0.id, $0) }) { first, _ in first }

        var attached: Set<String> = []
        let variants: [RestingVariant] = members.compactMap { member in
            if let stateAxis, let value = member.asks[stateAxis.name], value != stateAxis.resting {
                return nil
            }
            var asks = member.asks
            if let stateAxis {
                asks[stateAxis.name] = nil
            }
            var variant = RestingVariant(node: member, asks: asks, states: [], stateNodes: [:])
            guard let role else { return variant }
            let drawn = stateVariants(
                of: variant, role: role, axis: stateAxis, parameters: parameters, matcher: matcher, nodes: byID
            )
            attached.formUnion(drawn.nodes.values.map(\.id))
            variant.stateNodes = drawn.nodes
            variant.states = drawn.states + RoleStateMapping.smartDefaults(for: role)
                .filter { smart in !drawn.states.contains { $0.name == smart.name } }
            return variant
        }
        if let stateAxis {
            for member in members {
                guard let state = member.asks[stateAxis.name], state != stateAxis.resting, !attached.contains(member.id) else { continue }
                problems.append(VariantSetProblem(
                    nodeID: member.id,
                    message: "state variant \"\(member.name ?? member.id)\" belongs to no resting variant with its parameter values, so no call draws it"
                ))
            }
        }

        var actions: [ActionDefinition] = []
        var bindings: [BindingDefinition] = []
        if let first = live.first?.tree {
            extractInteractiveMetadata(from: first, actions: &actions, bindings: &bindings)
            walkDescendants(of: first, actions: &actions, bindings: &bindings)
        }
        return ComponentDefinition(
            id: node.id,
            name: CodeGenName.typeName(node.common.name ?? node.id),
            sourceNode: node,
            props: props,
            actions: actions,
            bindings: bindings,
            role: role,
            variantSet: VariantSetDefinition(
                parameters: parameters, stateAxis: stateAxis, variants: variants, members: members,
                problems: problems, matcher: matcher
            )
        )
    }

    /// Says, for each node named like the set with a state after a colon, that the set
    /// ignores it.
    ///
    /// - Parameters:
    ///   - set: The set's component.
    ///   - siblings: The top-level nodes that are not components.
    static func noteIgnoredSiblings(of set: inout ComponentDefinition, among siblings: [PenNode]) {
        let name = set.sourceNode.common.name ?? set.id
        for sibling in siblings {
            guard let siblingName = sibling.common.name, let colon = siblingName.lastIndex(of: ":"),
                  siblingName[..<colon] == name
            else { continue }
            set.variantSet?.problems.append(VariantSetProblem(
                nodeID: sibling.id,
                message: "\"\(siblingName)\" is ignored as a state of the variants set \"\(name)\": a set draws its states as variants"
            ))
        }
    }

    // MARK: - Reading

    /// The `codegen.role` a node writes.
    private static func role(of node: PenNode) -> ComponentRole? {
        guard case let .string(role)? = node.common.metadata?[woodcase: .role] else { return nil }
        return ComponentRole(rawValue: role)
    }

    /// The set's axes as parameters, and the one that is the state axis: the first, by
    /// name, whose values after the first all are states the role knows.
    private static func axes(
        of matcher: ComponentVariantSet, role: ComponentRole?, problems: inout [VariantSetProblem], setID: String
    ) -> (parameters: [VariantParameter], stateAxis: VariantStateAxis?) {
        var parameters: [VariantParameter] = []
        var stateAxis: VariantStateAxis?
        for (name, values) in matcher.axes.sorted(by: { $0.key < $1.key }) {
            let namesStates = role.map { role in
                values.count >= 2 && values.dropFirst().allSatisfy {
                    RoleStateMapping.trigger(for: role, state: $0.lowercased()) != nil
                }
            } ?? false
            if namesStates, stateAxis == nil, let resting = values.first {
                stateAxis = VariantStateAxis(name: name, resting: resting, states: Array(values.dropFirst()))
                continue
            }
            if namesStates, let chosen = stateAxis {
                problems.append(VariantSetProblem(
                    nodeID: setID,
                    message: "axis \"\(name)\" also names states, but \"\(chosen.name)\" is the state axis: \"\(name)\" is a parameter"
                ))
            }
            parameters.append(VariantParameter(name: name, values: values))
        }
        return (parameters, stateAxis)
    }

    /// The states a resting variant has drawn: for each value of the state axis, the
    /// variant Pen draws for the variant's own parameter values with that state, when it
    /// asks that state.
    private static func stateVariants(
        of variant: RestingVariant, role: ComponentRole, axis: VariantStateAxis?, parameters: [VariantParameter],
        matcher: ComponentVariantSet, nodes: [String: VariantNode]
    ) -> (states: [StateDefinition], nodes: [String: VariantNode]) {
        guard let axis else { return ([], [:]) }
        var selection: [String: String] = [:]
        for parameter in parameters {
            selection[parameter.name] = variant.asks[parameter.name] ?? parameter.defaultValue
        }
        var states: [StateDefinition] = []
        var drawn: [String: VariantNode] = [:]
        for state in axis.states {
            let name = state.lowercased()
            selection[axis.name] = state
            guard drawn[name] == nil, let trigger = RoleStateMapping.trigger(for: role, state: name),
                  let match = matcher.match(asking: selection), match.values[axis.name] == state,
                  let node = nodes[match.id]
            else { continue }
            let diff = NodeDiffer.diff(base: variant.node.sourceNode, variant: node.sourceNode)
            states.append(StateDefinition(
                name: name, trigger: trigger, source: .designerOverride,
                isStructural: diff.isStructural, deltas: diff.deltas, variantNode: node.sourceNode
            ))
            drawn[name] = node
        }
        return (states, drawn)
    }
}
