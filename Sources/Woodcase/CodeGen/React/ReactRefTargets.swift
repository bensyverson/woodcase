//
//  ReactRefTargets.swift
//  Woodcase
//

/// The nodes an instance can name, which an instance of something the module declares no
/// component for — a variants set, or a variant — is drawn from.
///
/// An instance of a set the module declares no component for is the variant it draws,
/// inlined as ``PenRefExpander`` prepares it, rather than a call to a component with no file.
struct ReactRefTargets {
    /// Every node a `ref` can name, by id.
    let registry: [String: PenNode]

    /// The component loops and variants sets of ``registry``.
    let loops: ComponentLoopIndex

    /// No targets: every instance is a call or a placeholder.
    init() {
        registry = [:]
        loops = ComponentLoopIndex(registry: [:])
    }

    /// The targets `document`'s pages hold.
    init(_ document: PenDocument) {
        registry = PenRefExpander.buildRegistry(from: document.allPageChildren)
        loops = ComponentLoopIndex(registry: registry)
    }

    /// The instance `node` of `data` cloned and patched, or `nil` when no node is named or
    /// it re-enters a component on `chain`.
    func prepare(_ node: PenNode, data: PenNode.RefData, chain: Set<String>) -> PenRefExpander.PreparedInstance? {
        guard registry[data.ref] != nil else { return nil }
        return PenRefExpander.prepareInstance(
            refNode: node, refData: data, registry: registry, visited: chain, cache: .init(loops: loops)
        )
    }
}
