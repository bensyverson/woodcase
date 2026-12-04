//
//  EditableDocument+DetachRekeyReader.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// What reading a repoint needs while keys are moved, built once per rewrite, and the
    /// repoints the reading writes out.
    final class DetachRekeyReader {
        /// The override-key resolvers.
        let cache: PenRefExpander.ResolverCache

        /// The ids no replacement may take.
        let taken: Set<String>

        /// The moves the keys read now take.
        var moves: [RepointMove] = []

        /// The moves of the repoints written out in stored `ref`s so far.
        var found: [RepointMove] = []

        /// The repoints written out so far in values the document does not hold, each
        /// placed as the value spells its repointing `ref`.
        var foundOutside: [FillInstanceDetacher.Repointed] = []

        /// The component-keeping detaches whose new ids the keys read take first, each
        /// with the `ref`s that reach its component.
        var componentRekeys: [(ComponentRekey, ComponentRekeyScope)] = []

        /// The stored node being read, or `nil` for a value the document does not hold.
        var storedIn: String?

        /// Component id → component, once a repoint asks.
        var registry: [String: PenNode]?

        /// Creates a reader that knows no moves yet.
        ///
        /// - Parameters:
        ///   - cache: The override-key resolvers.
        ///   - taken: The ids no replacement may take.
        init(cache: PenRefExpander.ResolverCache, taken: Set<String>) {
            self.cache = cache
            self.taken = taken
        }

        /// A key of an instance's map after ``componentRekeys``.
        ///
        /// - Parameters:
        ///   - key: The key as written.
        ///   - componentID: What the instance places.
        func renamingComponents(_ key: String, ofInstanceOf componentID: String) -> String {
            componentRekeys.reduce(key) { path, entry in
                entry.0.renaming(path, inside: entry.1.names.contains(componentID), instances: entry.1.instances)
            }
        }
    }
}
