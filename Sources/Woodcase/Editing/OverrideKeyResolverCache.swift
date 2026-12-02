//
//  OverrideKeyResolverCache.swift
//  Woodcase
//

import Foundation

/// The override-key resolvers, materialized components and injected-node walks of an
/// ``EditableDocument``, kept between edits.
///
/// Any edit can move a node a resolver placed, so the whole cache is dropped around
/// every mutation, and nothing is kept while one is running: what is read half way
/// through is not true afterwards.
///
/// The cache is owned by the document that made it and shares that document's
/// isolation: it is not `Sendable`.
final class OverrideKeyResolverCache {
    /// Component id → its resolver.
    private var resolvers: [String: PenOverrideKeyResolver] = [:]

    /// Alias component id → the resolver for the component its chain ends in.
    private var aliasResolvers: [String: PenOverrideKeyResolver] = [:]

    /// Component id → the component with its children.
    private var components: [String: PenNode] = [:]

    /// Instance chain → the nodes injected inside it. Each walk reads the walks of the
    /// chains around it several times over, so keeping them is what holds a read of
    /// nested fills to one walk per chain.
    private var injected: [[String]: [String: EditableDocument.InjectedNode]] = [:]

    /// How many injected-node walks have been made, kept or not: the count a read's cost
    /// is held to.
    private(set) var injectedWalks = 0

    /// How many mutations are running.
    private var mutations = 0

    /// Drops everything, and keeps nothing until ``endMutation()``.
    func beginMutation() {
        mutations += 1
        removeAll()
    }

    /// Ends a mutation begun with ``beginMutation()``.
    func endMutation() {
        mutations -= 1
        removeAll()
    }

    /// Drops everything kept.
    func removeAll() {
        resolvers.removeAll()
        aliasResolvers.removeAll()
        components.removeAll()
        injected.removeAll()
    }

    /// The resolver kept for a component, or the one `build` makes.
    func resolver(for componentID: String, _ build: () -> PenOverrideKeyResolver?) -> PenOverrideKeyResolver? {
        if let kept = resolvers[componentID] {
            return kept
        }
        let built = build()
        if mutations == 0 {
            resolvers[componentID] = built
        }
        return built
    }

    /// The resolver kept for an alias, or the one `build` makes.
    func aliasResolver(for ref: String, _ build: () -> PenOverrideKeyResolver?) -> PenOverrideKeyResolver? {
        if let kept = aliasResolvers[ref] {
            return kept
        }
        let built = build()
        if mutations == 0 {
            aliasResolvers[ref] = built
        }
        return built
    }

    /// The injected nodes kept for an instance chain, or the ones `build` walks.
    func injectedNodes(
        insideInstances chain: [String], _ build: () -> [String: EditableDocument.InjectedNode]
    ) -> [String: EditableDocument.InjectedNode] {
        if let kept = injected[chain] {
            return kept
        }
        injectedWalks += 1
        let built = build()
        if mutations == 0 {
            injected[chain] = built
        }
        return built
    }

    /// The component kept under an id, or the one `build` materializes.
    func component(_ componentID: String, _ build: () -> PenNode?) -> PenNode? {
        if let kept = components[componentID] {
            return kept
        }
        let built = build()
        if mutations == 0 {
            components[componentID] = built
        }
        return built
    }
}
