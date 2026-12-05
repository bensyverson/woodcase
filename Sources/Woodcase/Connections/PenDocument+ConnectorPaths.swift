//
//  PenDocument+ConnectorPaths.swift
//  Woodcase
//

import Foundation

extension PenDocument {
    /// Whether any node of the document, at any depth, is a connection.
    var hasConnection: Bool {
        var pending = allPageChildren
        while let node = pending.popLast() {
            if case .connection = node.kind {
                return true
            }
            pending += node.kind.inlineChildren
        }
        return false
    }
}

public extension PenDocument {
    /// The document with every connection, at any depth, replaced by the `path` a file
    /// stores it as (``PenNode/storedAsConnectorPath(along:)``).
    ///
    /// Pen deletes a `connection` node when it saves a file, and keeps a path and every key
    /// of its metadata, so ``PenParser`` applies this to every document it writes to a file,
    /// and every parse reads such a path back as the connection. The result is for
    /// encoding: Woodcase reads no connection out of it until it is written and parsed.
    ///
    /// - Parameter routes: Each top-level connection's route on its page's canvas. A
    ///   connection with none — not laid out, an end naming no node, or not at the top
    ///   level, whose canvas route would be in the wrong frame — is written with no
    ///   geometry.
    /// - Returns: The document, connections stored as paths; `self` when it has none.
    /// - Throws: Whatever encoding an end's extra keys throws.
    func storingConnectorsAsPaths(routes: PenConnectorRoutes) throws -> PenDocument {
        guard hasConnection else { return self }
        var failure: (any Error)?
        let stored = mappingPageChildren { children in
            PenTreeRewrite.rewrite(children, context: true) { node, isTopLevel in
                do {
                    let route = isTopLevel ? routes[node.id] : nil
                    return try .descend(node.storedAsConnectorPath(along: route), false)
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
