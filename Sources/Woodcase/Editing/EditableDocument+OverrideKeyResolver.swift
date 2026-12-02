//
//  EditableDocument+OverrideKeyResolver.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// The resolver for the keys of an instance of one component, kept until the next
    /// edit.
    ///
    /// - Parameter componentID: The component root the instance places, its alias chain
    ///   already followed.
    /// - Returns: The resolver, or `nil` when the document holds no such component.
    func overrideKeyResolver(ofComponent componentID: String) -> PenOverrideKeyResolver? {
        _overrideKeys.resolver(for: componentID) {
            guard let component = materializedComponent(componentID) else { return nil }
            return PenOverrideKeyResolver(component: component, loops: componentLoopIndex) {
                materializedComponent($0)
            }
        }
    }

    /// The resolver for the keys of an instance of a component that is an alias, read
    /// from the component the expansion clones: the end of the chain with each link's
    /// overrides applied, so the nodes a link writes by filling a slot have keys too.
    ///
    /// - Parameter ref: The component id a `ref` names.
    /// - Returns: The resolver, or `nil` when `ref` names no alias this document can
    ///   follow.
    func aliasKeyResolver(ofRef ref: String) -> PenOverrideKeyResolver? {
        guard case .ref? = reusableComponent(ref)?.kind else { return nil }
        var registry: [String: PenNode] = [:]
        var next: String? = ref
        while let id = next, registry[id] == nil, let link = materializedComponent(id) {
            registry[id] = link
            next = if case let .ref(data) = link.kind {
                data.ref
            } else {
                nil
            }
        }
        let loops = componentLoopIndex
        guard let (component, _) = PenRefExpander.resolveChain(of: ref, registry: registry, visited: [], loops: loops)
        else { return nil }
        return PenOverrideKeyResolver(component: component, loops: loops) { materializedComponent($0) }
    }

    /// One component with its children, from the store or an import.
    private func materializedComponent(_ componentID: String) -> PenNode? {
        _overrideKeys.component(componentID) {
            if componentRegistry[componentID] != nil {
                return try? materializeSubtree(rootID: componentID)
            }
            return importedStore.expansionRegistry[componentID]
        }
    }
}
