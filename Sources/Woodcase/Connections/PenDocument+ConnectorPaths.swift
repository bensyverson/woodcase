//
//  PenDocument+ConnectorPaths.swift
//  Woodcase
//

import Foundation

extension PenDocument {
    /// Whether any node of the document, at any depth, is a connection, one an instance
    /// override holds included.
    var hasConnection: Bool {
        var pending = allPageChildren
        while let node = pending.popLast() {
            switch node.kind {
            case .connection:
                return true
            case let .ref(data):
                if data.descendants?.values.contains(where: { PenConnectorOverrideNodes.holdsConnection($0.properties) }) == true {
                    return true
                }
            default:
                pending += node.kind.inlineChildren
            }
        }
        return false
    }
}

public extension PenDocument {
    /// The document with every connection, at any depth, replaced by the `path` a file
    /// stores it as (``PenNode/storedAsConnectorPath(along:keeping:)``), one an instance
    /// override holds included.
    ///
    /// Pen deletes a `connection` node when it saves a file, and keeps a path and every key
    /// of its metadata, so ``PenParser`` applies this to every document it writes to a file,
    /// and every parse reads such a path back as the connection. The result is for
    /// encoding: Woodcase reads no connection out of it until it is written and parsed.
    ///
    /// - Parameter routes: Each top-level connection's route on its page's canvas, and the
    ///   line a file last drew for a connection. A connection with no route — not laid
    ///   out, an end naming no node, or not at the top level, whose canvas route would be
    ///   in the wrong frame — is written with its kept line, or with no geometry.
    /// - Returns: The document, connections stored as paths; `self` when it has none.
    /// - Throws: Whatever encoding an end's extra keys throws.
    func storingConnectorsAsPaths(routes: PenConnectorRoutes) throws -> PenDocument {
        guard hasConnection else { return self }
        var failure: (any Error)?
        let stored = mappingPageChildren { children in
            PenTreeRewrite.rewrite(children, context: true) { node, isTopLevel in
                do {
                    return try .descend(node.storingConnectors(routes: routes, isTopLevel: isTopLevel), false)
                } catch {
                    failure = failure ?? error
                    return .keep(node)
                }
            }
        }
        if let failure {
            throw failure
        }
        return stored
    }
}

private extension PenNode {
    /// This node with the connection it is, or those its instance overrides hold,
    /// stored as paths.
    func storingConnectors(routes: PenConnectorRoutes, isTopLevel: Bool) throws -> PenNode {
        switch kind {
        case .connection:
            return try storedAsConnectorPath(along: isTopLevel ? routes[id] : nil, keeping: routes.line(of: id))
        case var .ref(data):
            guard let descendants = data.descendants,
                  descendants.values.contains(where: { PenConnectorOverrideNodes.holdsConnection($0.properties) })
            else { return self }
            data.descendants = try descendants.mapValues {
                try PenDescendantOverride(properties: PenConnectorOverrideNodes.storing($0.properties, lines: routes))
            }
            var node = self
            node.kind = .ref(data)
            return node
        default:
            return self
        }
    }
}
