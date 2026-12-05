//
//  SwiftUIComponentScope.swift
//  Woodcase
//

/// What the node emitter knows about components while it writes one file: every component
/// the module declares, every reusable node an instance can name, the props of the
/// component whose body it is writing, and the components already being drawn above it.
struct SwiftUIComponentScope: Friendly {
    /// The components the module declares a view struct for, by component id.
    var components: [String: SwiftUIComponent] = [:]

    /// The reusable variants the module draws as a state of a component's view (a tab bar's
    /// `TabBar:home`), by the variant's id.
    var variants: [String: Variant] = [:]

    /// The id of the variants set each of its variants belongs to, by the variant's id: a
    /// `ref` to a variant is a call to the set's view.
    var variantOwners: [String: String] = [:]

    /// Every reusable node in the document, by id: what an instance is inlined from, which
    /// includes reusable nodes that are no analyzed component (a state variant).
    var reusable: [String: PenNode] = [:]

    /// ``reusable`` as an ID path into a nested instance enters it, which judges an override
    /// of a node inside one (``InstanceOverrides``).
    var nested = NestedComponents.none

    /// The component loops among ``reusable``, which stop an inlined copy where the
    /// expansion stops (``ComponentLoop``).
    var loops = ComponentLoopIndex.empty

    /// The props of the component whose body is being written, by the id of the node each
    /// is read at; empty in a page and in an inlined copy.
    var bound: [String: [SwiftUIProp]] = [:]

    /// The props of the component whose body is being written that forward into a nested
    /// instance, by the id of that instance's `ref` node: its call passes them on.
    var forwards: [String: [SwiftUIProp]] = [:]

    /// The slots of the component whose body is being written, by the id of the frame
    /// each is drawn in; empty in a page and in an inlined copy.
    var slots: [String: SwiftUISlot] = [:]

    /// The document's theme, which views read variables through; `nil` when the document has
    /// neither themes nor variables.
    var theme: SwiftUITheme?

    /// The component ids on the way down to the node being written, so an instance of a
    /// component inside itself is caught rather than inlined forever.
    var chain: Set<String> = []

    /// The id of the text node drawn as the component's `TextField`, in a text input's
    /// body; `nil` everywhere else.
    var textField: String?

    /// The frames whose fill covers everything their descendants cast into their outer
    /// shadows, which cast them from their own silhouette alone.
    var shadowCover = SwiftUIShadowCover()

    /// A scope with no components, for a page of a document without any.
    init() {}

    /// The scope of a module of `components`, named by `typeNames`, over `document`'s
    /// reusable nodes, reading variables through `theme`.
    init(document: PenDocument, components: [ComponentDefinition], typeNames: [String: String], theme: SwiftUITheme? = nil) {
        reusable = PenRefExpander.buildRegistry(from: document.allPageChildren)
        loops = ComponentLoopIndex(registry: reusable)
        nested = NestedComponents(registry: reusable)
        shadowCover = SwiftUIShadowCover(document: document)
        self.theme = theme
        for definition in components {
            let name = typeNames[definition.id] ?? definition.name
            self.components[definition.id] = SwiftUIComponent(definition, typeName: name, theme: theme)
            for member in definition.variantSet?.matcher.members ?? [] {
                variantOwners[member.id] = definition.id
            }
            for state in definition.states {
                guard let id = definition.variantIDs[state.name], let node = state.variantNode, node.id == id else { continue }
                variants[id] = Variant(componentID: definition.id, state: state)
            }
        }
        dropUnforwardableProps()
    }

    /// Leaves out the props that forward to a prop the nested component's struct does not
    /// declare (the nested body cannot read it), so an instance that overrides one is
    /// inlined rather than called with an argument nothing takes; repeated, since the
    /// nested prop may itself have been a forward.
    private mutating func dropUnforwardableProps() {
        var changed = true
        while changed {
            changed = false
            for (id, component) in components {
                let kept = component.props.filter { prop in
                    guard let forward = prop.definition.forward else { return true }
                    return components[forward.componentID]?.props.contains { $0.definition.name == forward.propName } == true
                }
                guard kept.count != component.props.count else { continue }
                let keptNames = Set(kept.map(\.definition.name))
                components[id]?.unbound += component.props.map(\.definition).filter { !keptNames.contains($0.name) }
                components[id]?.props = kept
                changed = true
            }
        }
    }

    /// A reusable variant drawn as one state of a component's view.
    struct Variant: Friendly {
        /// The id of the component whose view draws it.
        var componentID: String

        /// The state it is; its ``StateDefinition/variantNode`` is the variant's own tree.
        var state: StateDefinition
    }

    /// This scope inside `component`'s body: its props and slots bound, it on the chain.
    func drawing(_ component: SwiftUIComponent) -> Self {
        var scope = self
        scope.bound = component.propsByNodeID
        scope.forwards = Dictionary(grouping: component.props.filter { $0.definition.forward != nil }) {
            $0.definition.forward?.refID ?? ""
        }
        scope.slots = component.slotsByNodeID
        scope.chain = [component.definition.id]
        return scope
    }

    /// This scope inside an inlined copy: no props or slots bound, `chain` on the way down.
    func inlining(chain: Set<String>) -> Self {
        var scope = self
        scope.bound = [:]
        scope.forwards = [:]
        scope.slots = [:]
        scope.chain = chain
        scope.textField = nil
        return scope
    }

    /// The prop of `kind` read at the node `nodeID`, if the body binds one there.
    func prop(_ kind: SwiftUIProp.Kind, at nodeID: String) -> SwiftUIProp? {
        bound[nodeID]?.first { $0.kind == kind }
    }
}
