//
//  OverrideKeyResolverCache.swift
//  Woodcase
//

import Foundation

/// The override-key resolvers and materialized components of an ``EditableDocument``,
/// kept between edits.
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

    /// Component id → the component with its children.
    private var components: [String: PenNode] = [:]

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
        components.removeAll()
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
