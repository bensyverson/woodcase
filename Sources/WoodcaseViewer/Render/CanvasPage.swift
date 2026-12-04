//
//  CanvasPage.swift
//  WoodcaseViewer
//

import Foundation
import Woodcase

/// One page of a document: a separate canvas of artboards (format 2.26).
///
/// "Page" is also what this module calls a route's HTML (`Pages/`), so every name for
/// the document's kind carries the word *canvas*: this type, ``ViewState/canvasPage``,
/// ``PreparedDocument/canvasPages``. In a URL it is `?page=`, because that is what a
/// person reading the address sees on the switcher.
public struct CanvasPage: Friendly, Identifiable {
    /// Creates a canvas page.
    ///
    /// - Parameters:
    ///   - id: The page's id, unique among the document's pages and nodes.
    ///   - name: The page's name, or `nil` for a page a file left unnamed.
    public init(id: String, name: String? = nil) {
        self.id = id
        self.name = name
    }

    /// The page's id, which is what `?page=` carries.
    public let id: String

    /// The page's name, or `nil` for an unnamed page.
    public let name: String?

    /// What the switcher shows: the name, or the id for a page with no name.
    public var label: String {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return id }
        return name
    }
}
