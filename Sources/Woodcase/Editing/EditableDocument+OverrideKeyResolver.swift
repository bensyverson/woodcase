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
    /// overrides applied, so the nodes a link writes by filling a slot have keys too,
    /// and the ones it writes over have none. Kept until the next edit.
    ///
    /// - Parameter ref: The component id a `ref` names.
    /// - Returns: The resolver, or `nil` when `ref` names no alias this document can
    ///   follow.
    func aliasKeyResolver(ofRef ref: String) -> PenOverrideKeyResolver? {
        guard case .ref? = reusableComponent(ref)?.kind else { return nil }
        return _overrideKeys.aliasResolver(for: ref) {
            let loops = componentLoopIndex
            guard let (component, _) = PenRefExpander.resolveChain(
                of: ref, visited: [], loops: loops, lookup: { materializedComponent($0) }
            ) else { return nil }
            return PenOverrideKeyResolver(component: component, loops: loops) { materializedComponent($0) }
        }
    }

    /// A payload with its `descendants` keys as the variant it draws takes them
    /// (``PenVariantKeyCarrier``), so a reader keying overrides by the drawn tree finds
    /// them.
    ///
    /// - Parameter refData: The payload.
    /// - Returns: The payload; unchanged when it draws no variant.
    func carryingVariantKeys(_ refData: PenNode.RefData) -> PenNode.RefData {
        let loops = componentLoopIndex
        guard !loops.variants.isEmpty, let descendants = refData.descendants,
              let placed = componentPlacement(of: refData, onChain: []),
              loops.variants.setOfMember[placed.rootID] != nil,
              let variant = materializedComponent(placed.rootID)
        else { return refData }
        var result = refData
        result.descendants = PenVariantKeyCarrier(variant: variant, loops: loops)
            .carrying(descendants) { materializedComponent($0) }
        return result
    }

    /// Whether a path key of an instance goes below a nested instance that draws or
    /// holds a variant, which decides at expansion whether the rest names a node.
    ///
    /// - Parameters:
    ///   - key: The `descendants` key.
    ///   - refID: The instance's stored id.
    /// - Returns: `true` when the key cannot be judged from the component as authored.
    func isJudgedByAVariant(_ key: String, ofInstance refID: String) -> Bool {
        let steps = key.split(separator: NodeAddress.separator, maxSplits: 1).map(String.init)
        guard steps.count == 2, let component = componentRootID(placedBy: refID, insideInstances: []),
              let resolver = overrideKeyResolver(ofComponent: component)
        else { return false }
        return resolver.reachesVariants(below: steps[0])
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
