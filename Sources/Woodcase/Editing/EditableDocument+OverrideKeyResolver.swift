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
