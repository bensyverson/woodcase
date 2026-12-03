//
//  EditablePage.swift
//  Woodcase
//

import Foundation

/// One page of an ``EditableDocument``: its header, and the ids of its top-level nodes.
///
/// The nodes themselves live in the flat store (``EditableDocument/nodes``) beside those
/// of every other page. A page is not a node: it is no one's parent in
/// ``EditableDocument/parents``, and it shares only the id namespace.
public struct EditablePage: Friendly, Identifiable {
    /// Creates a page.
    ///
    /// - Parameters:
    ///   - id: The page's id, unique among the document's pages and nodes.
    ///   - name: The page's name; `nil` only as read from a file.
    ///   - extras: Other keys a file wrote on the page, preserved and never authored.
    ///   - rootIDs: The ids of the page's top-level nodes, in order.
    public init(id: String, name: String? = nil, extras: PenExtras = PenExtras(), rootIDs: [String] = []) {
        self.id = id
        self.name = name
        self.extras = extras
        self.rootIDs = rootIDs
    }

    /// The page's id, unique among the document's pages and nodes.
    public var id: String

    /// The page's name.
    public var name: String?

    /// Keys the file wrote on the page beyond its id, name and children.
    public var extras: PenExtras

    /// The ids of the page's top-level nodes, in order.
    public var rootIDs: [String]

    /// The page without its nodes, as a ``PenPage``.
    var header: PenPage {
        PenPage(id: id, name: name, children: [], extras: extras)
    }
}
