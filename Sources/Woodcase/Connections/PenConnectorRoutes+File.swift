//
//  PenConnectorRoutes+File.swift
//  Woodcase
//

import Foundation

public extension PenConnectorRoutes {
    /// Lays a document out as the file at `url` reads it and routes its connections.
    ///
    /// As ``settling(_:textMeasurer:)-(EditableDocument,_)``, through the read context a
    /// ``PenFileTransaction`` gives the file: the libraries it imports, loaded relative to
    /// it, so an end inside an instance of an imported component is routed, and `fonts`
    /// registering its declared faces before it is measured. This is what every writer
    /// that knows the file routes with — a transaction, a save, a migration, a create —
    /// and what an app with no layout of its own at hand passes
    /// ``PenParser/encodeForFile(_:connectorRoutes:)``. A document with no connection is
    /// not laid out.
    ///
    /// - Parameters:
    ///   - document: The document as written.
    ///   - url: The `.pen` file the document is read from or written to; its libraries are
    ///     loaded beside it.
    ///   - fonts: The resolver the document's fonts are registered through; `nil` measures
    ///     in the faces the process has.
    ///   - textMeasurer: How text is measured.
    /// - Returns: Every top-level connection's route.
    static func settling(
        _ document: PenDocument,
        at url: URL,
        fonts: GoogleFontResolver? = nil,
        textMeasurer: @escaping TextMeasurer = PenLayoutEngine.defaultTextMeasurer
    ) -> PenConnectorRoutes {
        guard document.hasConnection else { return PenConnectorRoutes() }
        let editable = PenFileTransaction.editableDocument(from: document, at: PenLocation(url).document, fonts: fonts)
        return settling(editable, textMeasurer: textMeasurer)
    }
}
