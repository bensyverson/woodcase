//
//  PenConnectorOverrideNodes.swift
//  Woodcase
//

import Foundation

/// The connections an instance override holds, which Woodcase keeps as raw JSON
/// (``PenDescendantOverride/properties``): a replacement node, the nodes of a
/// `children` list, and theirs in turn, a nested instance's overrides included.
///
/// A file stores them as connector paths like any other connection, so reading turns
/// each such path back into the `connection` object Woodcase holds, and writing turns
/// each `connection` object into its path. Every other raw node is left byte for byte.
enum PenConnectorOverrideNodes {
    /// The key of a node's type in its raw object.
    private static let typeKey = "type"

    /// The key of a node's children in its raw object, and of an override's.
    private static let childrenKey = "children"

    /// The key of a node's metadata in its raw object.
    private static let metadataKey = "metadata"

    /// The key of an instance's overrides in its raw object.
    private static let descendantsKey = "descendants"

    /// Whether an override holds a `connection` object at any depth.
    ///
    /// - Parameter properties: The override's raw properties.
    /// - Returns: Whether writing it would store a connection.
    static func holdsConnection(_ properties: [String: AnyCodable]) -> Bool {
        !connectionIDs(in: properties).isEmpty
    }

    /// The ids of the `connection` objects an override holds, at any depth.
    ///
    /// - Parameter properties: The override's raw properties.
    /// - Returns: Each connection's id; one with no id is left out.
    static func connectionIDs(in properties: [String: AnyCodable]) -> Set<String> {
        var ids: Set<String> = []
        _ = mapNodes(in: properties) { node in
            if node[typeKey] == .string(PenNode.NodeType.connection.rawValue), case let .string(id)? = node["id"] {
                ids.insert(id)
            }
            return nil
        }
        return ids
    }

    /// An override as Woodcase holds it: each connector path it holds read as the
    /// connection it stores (``PenNode/connection(storedIn:common:decoder:)``), and each
    /// connection in the form decoding gives (``PenNode/connectionCommon(_:)``).
    ///
    /// - Parameter properties: The override's raw properties, as read.
    /// - Returns: The properties as held; `properties` when they hold no connection.
    static func reading(_ properties: [String: AnyCodable]) -> [String: AnyCodable] {
        mapNodes(in: properties) { node in
            guard isConnectionLike(node), let decoded = try? decode(node), case .connection = decoded.kind else {
                return nil
            }
            return try? encode(decoded)
        }
    }

    /// An override as a file stores it: each `connection` object it holds written as its
    /// connector path, with no route (an override's node is not on the canvas where a
    /// route is), or with the line `lines` keeps for its id.
    ///
    /// - Parameters:
    ///   - properties: The override's raw properties.
    ///   - lines: The lines a file last drew, by connection id.
    /// - Returns: The properties to write.
    /// - Throws: Whatever decoding or encoding a connection throws.
    static func storing(_ properties: [String: AnyCodable], lines: PenConnectorRoutes) throws -> [String: AnyCodable] {
        var failure: (any Error)?
        let stored = mapNodes(in: properties) { node in
            guard node[typeKey] == .string(PenNode.NodeType.connection.rawValue) else { return nil }
            do {
                let connection = try decode(node)
                return try encode(connection.storedAsConnectorPath(along: nil, keeping: lines.line(of: connection.id)))
            } catch {
                failure = failure ?? error
                return nil
            }
        }
        if let failure {
            throw failure
        }
        return stored
    }

    // MARK: - Private

    /// Whether a raw node is a connection, or a path that may store one.
    private static func isConnectionLike(_ node: [String: AnyCodable]) -> Bool {
        switch node[typeKey] {
        case .string(PenNode.NodeType.connection.rawValue):
            true
        case .string(PenNode.NodeType.path.rawValue):
            if case let .dictionary(metadata)? = node[metadataKey] {
                PenMetadata(object: metadata)[woodcase: .connector] != nil
            } else {
                false
            }
        default:
            false
        }
    }

    /// A raw node decoded as a file's node.
    private static func decode(_ node: [String: AnyCodable]) throws -> PenNode {
        try JSONDecoder().decode(PenNode.self, from: JSONEncoder().encode(AnyCodable.dictionary(node)))
    }

    /// A node encoded as a raw object.
    private static func encode(_ node: PenNode) throws -> [String: AnyCodable] {
        guard case let .dictionary(object) = try JSONDecoder().decode(AnyCodable.self, from: JSONEncoder().encode(node)) else {
            return [:]
        }
        return object
    }

    /// The override with `transform` applied to every raw node it holds, outermost first;
    /// a node `transform` replaces is not walked further.
    ///
    /// - Parameters:
    ///   - properties: An override's raw properties: a replacement node when it has a
    ///     `type`, a patch otherwise, either with a `children` list.
    ///   - transform: The replacement for a node, or `nil` to keep it and walk into it.
    /// - Returns: The override; `properties` itself when nothing changed.
    private static func mapNodes(
        in properties: [String: AnyCodable],
        _ transform: ([String: AnyCodable]) -> [String: AnyCodable]?
    ) -> [String: AnyCodable] {
        if properties[typeKey] != nil {
            return mapNode(properties, transform)
        }
        return mappingChildren(of: properties, transform)
    }

    /// One raw node with `transform` applied to it, or else to what it holds.
    private static func mapNode(
        _ node: [String: AnyCodable],
        _ transform: ([String: AnyCodable]) -> [String: AnyCodable]?
    ) -> [String: AnyCodable] {
        if let replaced = transform(node) {
            return replaced
        }
        var node = mappingChildren(of: node, transform)
        if case let .dictionary(descendants)? = node[descendantsKey] {
            var mapped = descendants
            for (path, value) in descendants {
                if case let .dictionary(override) = value {
                    mapped[path] = .dictionary(mapNodes(in: override, transform))
                }
            }
            if mapped != descendants {
                node[descendantsKey] = .dictionary(mapped)
            }
        }
        return node
    }

    /// An object with `transform` applied to each node of its `children` list.
    private static func mappingChildren(
        of object: [String: AnyCodable],
        _ transform: ([String: AnyCodable]) -> [String: AnyCodable]?
    ) -> [String: AnyCodable] {
        guard case let .array(children)? = object[childrenKey] else { return object }
        let mapped: [AnyCodable] = children.map { child in
            guard case let .dictionary(node) = child else { return child }
            return .dictionary(mapNode(node, transform))
        }
        guard mapped != children else { return object }
        var object = object
        object[childrenKey] = .array(mapped)
        return object
    }
}
