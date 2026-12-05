//
//  PenConnectorRoutes.swift
//  Woodcase
//

import Foundation

/// Each connection's route on its page's canvas, by connection id: what a file writer hands
/// ``PenParser/encodeForFile(_:connectorRoutes:)`` so the `path` it writes for a connection
/// draws in Pen where Woodcase draws the connection.
///
/// Routing needs layout, and encoding does not lay anything out by itself. A host that has
/// laid the document out already — an editor, every frame — builds the routes from its
/// rects with ``init(document:layoutRects:)``; ``settling(_:textMeasurer:)`` lays a document
/// out to find them, which is what a writer handed no routes does.
public struct PenConnectorRoutes: Friendly {
    /// Creates routes from a table.
    ///
    /// - Parameters:
    ///   - routes: Each connection's route, by id.
    ///   - lines: The line a file last drew for a connection, by id, written for one with
    ///     no route.
    public init(_ routes: [String: PenNode.ConnectionData.Route] = [:], lines: [String: Line] = [:]) {
        self.routes = routes
        self.lines = lines
    }

    /// Each connection's route, by id, in its page's canvas coordinates.
    public var routes: [String: PenNode.ConnectionData.Route]

    /// The line a file last drew for a connection, by id: what a connection with no route
    /// is written with (``Line``).
    public var lines: [String: Line] = [:]

    /// The route of one connection, or `nil` when it has none.
    ///
    /// - Parameter connectionID: The connection's id.
    public subscript(connectionID: String) -> PenNode.ConnectionData.Route? {
        routes[connectionID]
    }

    /// Every top-level connection's route, page by page, from a document already laid out:
    /// the route ``PenNode/connectionRoute(in:)`` gives through each page's
    /// ``PenLayoutEngine/connectionEndpointRects(in:layoutRects:pageID:)``. A connection
    /// whose end names no node has none.
    ///
    /// - Parameters:
    ///   - document: The expanded, resolved document the layout ran on.
    ///   - layoutRects: The layout engine's parent-relative rects.
    public init(document: PenDocument, layoutRects: [String: PenRect]) {
        var routes: [String: PenNode.ConnectionData.Route] = [:]
        for page in document.pages {
            let connections = page.children.filter { node in
                if case .connection = node.kind {
                    true
                } else {
                    false
                }
            }
            guard !connections.isEmpty else { continue }
            let rects = PenLayoutEngine.connectionEndpointRects(in: document, layoutRects: layoutRects, pageID: page.id)
            for node in connections {
                routes[node.id] = node.connectionRoute(in: rects)
            }
        }
        self.routes = routes
    }

    /// Lays a document out on the canvas and routes its connections.
    ///
    /// The layout is the canvas's — instances expanded with their definitions kept,
    /// variables resolved under the default theme — measured with the faces the process
    /// has. A document with no connection is not laid out.
    ///
    /// - Parameters:
    ///   - document: The document as written.
    ///   - textMeasurer: How text is measured.
    /// - Returns: Every top-level connection's route.
    public static func settling(
        _ document: PenDocument,
        textMeasurer: @escaping TextMeasurer = PenLayoutEngine.defaultTextMeasurer
    ) -> PenConnectorRoutes {
        guard document.hasConnection else { return PenConnectorRoutes() }
        return settling(EditableDocument(from: document), textMeasurer: textMeasurer)
    }

    /// Lays an open document out on the canvas and routes its connections: as
    /// ``settling(_:textMeasurer:)``, through the document's read context, so an instance of
    /// an imported component expands and the document's fonts are registered first.
    ///
    /// - Parameters:
    ///   - document: The open document.
    ///   - textMeasurer: How text is measured.
    /// - Returns: Every top-level connection's route.
    public static func settling(
        _ document: EditableDocument,
        textMeasurer: @escaping TextMeasurer = PenLayoutEngine.defaultTextMeasurer
    ) -> PenConnectorRoutes {
        let hasConnection = document.nodes.values.contains { node in
            if case .connection = node.kind {
                true
            } else {
                false
            }
        }
        guard hasConnection else { return PenConnectorRoutes() }
        let resolved = PenVariableResolver.resolve(document.expanded(for: .canvas))
        document.registerFonts(forSettling: resolved)
        return PenConnectorRoutes(document: resolved, layoutRects: PenLayoutEngine.layout(resolved, textMeasurer: textMeasurer))
    }
}
