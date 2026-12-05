//
//  NodePropertyCodec+Vocabulary.swift
//  Woodcase
//

import Foundation

/// The property vocabulary across every node type, for a question asked of no one
/// node: "does any node take this path?"
public extension NodePropertyCodec {
    /// Every property path some node type takes: the `common.*`, `codegen.*` and
    /// `note.*` paths and each type's `kind.*` paths.
    ///
    /// A node of a type Woodcase has no schema for may carry other `kind.*` keys; those
    /// are the node's own, and a caller holding the node asks ``paths(for:)``.
    static let definedPaths: Set<String> = PenNode.NodeType.allCases.reduce(
        commonPaths.union(naturalCommonPaths).union(naturalCodegenPaths).union(naturalNotePaths)
    ) { paths, type in
        paths.union(PropertyDiff.allKindKeys(type))
    }

    /// Whether some node type takes a path, as a read would accept it.
    ///
    /// One of ``definedPaths``, a deep key below a deep-keyed property
    /// (`common.metadata.woodcase.tint`) or a `codegen.*` path, or an `extras.<key>`
    /// path — the forms ``value(at:of:)`` reads.
    ///
    /// - Parameter path: The path as written.
    /// - Returns: `false` for a path no node of any known type could answer, such as
    ///   `kind.contnet` or an unprefixed `content`.
    static func isDefinedPath(_ path: String) -> Bool {
        definedPaths.contains(path)
            || naturalStoragePath(of: path) != nil
            || deepKey(of: path) != nil
            || isExtrasPath(path)
    }

    /// The node types whose own `kind.*` vocabulary has this path.
    ///
    /// - Parameter path: A `kind.*` path.
    /// - Returns: The types, in declaration order; empty for a path no type's kind has.
    internal static func types(taking path: String) -> [PenNode.NodeType] {
        PenNode.NodeType.allCases.filter { PropertyDiff.allKindKeys($0).contains(path) }
    }
}
