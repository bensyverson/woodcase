//
//  SwiftUIComponent.swift
//  Woodcase
//

/// A reusable component as the SwiftUI emitter writes it: a view struct's name, the
/// props its body can read and the slots a caller fills.
struct SwiftUIComponent: Friendly {
    /// The analyzed component.
    var definition: ComponentDefinition

    /// The view struct's name, unique in the module.
    var typeName: String

    /// The props the struct declares, in the analyzer's order (by name).
    var props: [SwiftUIProp]

    /// The analyzed props the body cannot read, which the struct leaves out.
    var unbound: [PropDefinition]

    /// What the props' defaults could not write, for the component's warning.
    var unemitted: [String]

    /// The slots the struct takes content for, in document order.
    var slots: [SwiftUISlot]

    /// The type as a reference to it names it: ``typeName``, followed for a component with
    /// slots by the default type of each, which is what a bare call infers
    /// (`Panel<PanelListDefault>`).
    var referenceType: String {
        slots.isEmpty ? typeName : typeName + "<" + slots.map(\.defaultType).joined(separator: ", ") + ">"
    }

    /// The frames marked `slot` the struct draws as plain frames, for the component's warning.
    var refusedSlots: [SwiftUISlot.Refusal]

    /// The analyzed props read inside a slot's default content, which a caller's content
    /// replaces; the struct leaves them out.
    var slotted: [PropDefinition]

    /// The component `definition`, named `typeName`, its props bound where its tree lets
    /// the body read them; a color prop may default to a variable of `theme`.
    init(_ definition: ComponentDefinition, typeName: String, theme: SwiftUITheme? = nil) {
        self.definition = definition
        self.typeName = typeName
        let nodes = Self.nodes(of: definition)
        var props: [SwiftUIProp] = []
        var unbound: [PropDefinition] = []
        var unemitted: [String] = []
        let control = SwiftUIControl(definition)
        let taken = Set(definition.props.map { SwiftUIProp.identifier($0.name) })
            .union(control?.memberNames ?? []).union(control?.faces.map(\.property) ?? [])
        // A set's variants are trees of their own, which draw any slot as a frame.
        let found = definition.isVariantSet
            ? (slots: [], refused: [])
            : SwiftUISlot.slots(in: definition.sourceNode, typeName: typeName, taken: taken)
        let inDefaults = Set(found.slots.flatMap { $0.defaultContent.flatMap { Self.nodesByID(in: $0).keys } })
        var slotted: [PropDefinition] = []
        for prop in definition.props {
            // A forward is inside a slot's default content when the instance it passes through is.
            if let target = prop.forward?.refID ?? prop.targetNodeID, inDefaults.contains(target) {
                slotted.append(prop)
            } else if var bound = SwiftUIProp(
                prop, target: prop.forward?.leaf ?? prop.targetNodeID.flatMap { nodes[$0] }, theme: theme, unemitted: &unemitted
            ) {
                if Self.defaultsDiffer(prop, in: definition.variantSet), bound.canDefaultPerVariant {
                    bound.nilByDefault = true
                    bound.defaultValue = "nil"
                }
                props.append(bound)
            } else {
                unbound.append(prop)
            }
        }
        self.props = props
        self.unbound = unbound
        self.unemitted = unemitted
        slots = found.slots
        refusedSlots = found.refused
        self.slotted = slotted
    }

    /// The definition with only the props the struct declares: what an instance's
    /// overrides are measured against (``InstanceOverrides``).
    var bindable: ComponentDefinition {
        var copy = definition
        let names = Set(props.map(\.definition.name))
        copy.props = definition.props.filter { names.contains($0.name) }
        // A set's instance is judged against the variant it draws, whose props these are.
        if var set = copy.variantSet {
            for index in set.members.indices {
                set.members[index].props = set.members[index].props.filter { names.contains($0.name) }
            }
            copy.variantSet = set
        }
        return copy
    }

    /// The struct's props by the id of the node each is read at.
    var propsByNodeID: [String: [SwiftUIProp]] {
        Dictionary(grouping: props) { $0.definition.targetNodeID ?? "" }
    }

    /// The struct's slots by the id of their frame.
    var slotsByNodeID: [String: SwiftUISlot] {
        Dictionary(slots.map { ($0.frame.id, $0) }) { first, _ in first }
    }

    /// The nodes a prop of `definition` can read, by id: the component's own tree, or every
    /// variant of a set.
    private static func nodes(of definition: ComponentDefinition) -> [String: PenNode] {
        guard let set = definition.variantSet else { return nodesByID(in: definition.sourceNode) }
        return set.members.reduce(into: [:]) { nodes, member in
            nodes.merge(nodesByID(in: member.sourceNode)) { first, _ in first }
        }
    }

    /// Whether some variant of `set` defaults the prop named as `prop` to something else.
    private static func defaultsDiffer(_ prop: PropDefinition, in set: VariantSetDefinition?) -> Bool {
        guard let set else { return false }
        let defaults = set.members.compactMap { member in member.props.first { $0.name == prop.name } }
        return defaults.contains { $0.defaultValue != prop.defaultValue }
    }

    /// The nodes of the component's own tree, by id; nested instances' nodes are theirs.
    static func nodesByID(in root: PenNode) -> [String: PenNode] {
        var nodes: [String: PenNode] = [:]
        var pending = [root]
        while let node = pending.popLast() {
            nodes[node.id] = node
            pending.append(contentsOf: node.kind.inlineChildrenIfPresent ?? [])
        }
        return nodes
    }
}
