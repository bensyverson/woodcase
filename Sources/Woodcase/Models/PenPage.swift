//
//  PenPage.swift
//  Woodcase
//

import Foundation

/// One page of a document: a separate canvas whose nodes are positioned in its own
/// coordinates (format 2.26).
///
/// A page is a type of its own, not a ``PenNode`` kind, so a page cannot sit inside a
/// node or another page. A file that writes one there, or writes nodes outside any
/// page, is repaired as it is read (<doc:PenEngine>, *Pages*). "Page" here always means
/// a document page; code generation's pages are screens it emits.
///
/// Pen keeps a page's `id`, `name` and `children` and strips everything else when it
/// saves. Woodcase keeps what a file wrote in ``extras``, never writes anything there
/// itself, and `woodcase lint` names it.
public struct PenPage: Friendly, Identifiable {
    /// The id Pen gives the page it makes for a file that had none.
    public static let defaultID = "page"

    /// The name Pen gives that page.
    public static let defaultName = "Page 1"

    /// The value of a page object's `type` key.
    public static let typeName = "page"

    /// Creates a page.
    ///
    /// - Parameters:
    ///   - id: The page's id, unique among the document's pages and nodes.
    ///   - name: The page's name; Pen names an unnamed page when it saves.
    ///   - children: The page's top-level nodes.
    ///   - extras: Other keys a file wrote on the page.
    public init(
        id: String = PenPage.defaultID,
        name: String? = PenPage.defaultName,
        children: [PenNode] = [],
        extras: PenExtras = PenExtras()
    ) {
        self.id = id
        self.name = name
        self.children = children
        self.extras = extras
    }

    /// The page's id, unique among the document's pages and nodes.
    public var id: String

    /// The page's name.
    public var name: String?

    /// The page's top-level nodes, in the page's coordinates.
    public var children: [PenNode]

    /// Keys the file wrote on the page beyond the ones above, `metadata` among them,
    /// kept verbatim. Pen strips them.
    public var extras: PenExtras

    /// The id for a new page: ``defaultID``, or `page2`, `page3` and so on, the first
    /// that no node and no page holds, as Pen picks it.
    ///
    /// - Parameter taken: Every id in use.
    /// - Returns: The id.
    public static func newID(avoiding taken: Set<String>) -> String {
        var id = defaultID
        var number = 1
        while taken.contains(id) {
            number += 1
            id = "\(defaultID)\(number)"
        }
        return id
    }
}
