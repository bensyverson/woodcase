//
//  PenConnectorRoutes+KeptLines.swift
//  Woodcase
//

import Foundation

public extension PenConnectorRoutes {
    /// These routes, with the line `file` draws for each of `document`'s connections that
    /// has no route (``Line``).
    ///
    /// A writer that is about to replace a file passes the file's bytes, so a connection
    /// it cannot route — an end naming no node, one below the top level, one an instance
    /// override holds — keeps the line Pen shows for it rather than losing it. Reading a
    /// connector path leaves the line out of the connection, so the bytes are the only
    /// place it is. The file is read only when some connection lacks a route.
    ///
    /// - Parameters:
    ///   - file: The bytes of the file `document` is about to replace.
    ///   - document: The document to be written.
    /// - Returns: The routes, with a line for each unrouted connection the file draws.
    func keepingLines(drawnIn file: Data, for document: PenDocument) -> PenConnectorRoutes {
        let unrouted = Self.unroutedConnectionIDs(in: document, routes: self)
        guard !unrouted.isEmpty, let tree = try? JSONDecoder().decode(AnyCodable.self, from: file) else { return self }
        var kept = self
        var pending = [tree]
        while let value = pending.popLast() {
            switch value {
            case let .array(items):
                pending += items
            case let .dictionary(object):
                if case let .string(id)? = object["id"], unrouted.contains(id), kept.lines[id] == nil,
                   object["type"] == .string(PenNode.NodeType.path.rawValue),
                   let line = Self.line(of: object)
                {
                    kept.lines[id] = line
                }
                pending += object.values
            default:
                break
            }
        }
        return kept
    }

    // MARK: - Private

    /// The ids of every connection of `document` that `routes` gives no route.
    private static func unroutedConnectionIDs(in document: PenDocument, routes: PenConnectorRoutes) -> Set<String> {
        var ids: Set<String> = []
        var pending = document.allPageChildren
        while let node = pending.popLast() {
            switch node.kind {
            case .connection where routes[node.id] == nil:
                ids.insert(node.id)
            case let .ref(data):
                for override in (data.descendants ?? [:]).values {
                    ids.formUnion(PenConnectorOverrideNodes.connectionIDs(in: override.properties))
                }
            default:
                pending += node.kind.inlineChildren
            }
        }
        return ids
    }

    /// The line a raw connector path draws, or `nil` for an object that is not one.
    private static func line(of object: [String: AnyCodable]) -> Line? {
        guard case let .dictionary(metadata)? = object["metadata"],
              PenMetadata(object: metadata)[woodcase: .connector] != nil
        else { return nil }
        return try? JSONDecoder().decode(Line.self, from: JSONEncoder().encode(AnyCodable.dictionary(object)))
    }
}
