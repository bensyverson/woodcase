//
//  EditableDocument+Savepoint.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Everything a write can change, held so the document can go back to it.
    ///
    /// Taking one copies no storage until the document is next written, which then
    /// copies the tables that write reaches.
    struct Savepoint: Friendly {
        var nodes: [String: PenNode]
        var children: [String: [String]]
        var parents: [String: String]
        var pages: [EditablePage]
        var componentRegistry: [String: PenNode]
        var version: String
        var themes: [String: [String]]?
        var imports: [String: String]?
        var variables: [String: PenVariable]?
        var fileToken: String?
        var fonts: [PenFontDeclaration]?
        var extras: PenExtras

        /// Whether the flat store already disagreed with the CRDT.
        var placementUnsettled: Bool

        /// The CRDT's state, or `nil` outside collaborative mode.
        var crdt: CRDTSnapshot?
    }

    /// The document as it stands now.
    ///
    /// - Returns: A point ``restore(_:)`` returns to.
    func savepoint() -> Savepoint {
        Savepoint(
            nodes: nodes, children: children, parents: parents, pages: pages,
            componentRegistry: componentRegistry, version: version, themes: themes, imports: imports,
            variables: variables, fileToken: fileToken, fonts: fonts, extras: extras,
            placementUnsettled: _placementUnsettled, crdt: crdtDocument?.snapshot()
        )
    }

    /// Puts the document back as it stood at a savepoint, and drops every cache.
    ///
    /// This writes the state back rather than replaying operations against it, so no
    /// guard that judges an edit can refuse any part of it. The CRDT goes back with the
    /// flat store, so use it only for work whose operations were never handed to a peer.
    ///
    /// - Parameter savepoint: A savepoint of this document.
    func restore(_ savepoint: Savepoint) {
        nodes = savepoint.nodes
        children = savepoint.children
        parents = savepoint.parents
        pages = savepoint.pages
        rootPages = Self.rootIndex(of: savepoint.pages)
        componentRegistry = savepoint.componentRegistry
        version = savepoint.version
        themes = savepoint.themes
        imports = savepoint.imports
        variables = savepoint.variables
        fileToken = savepoint.fileToken
        fonts = savepoint.fonts
        extras = savepoint.extras
        _placementUnsettled = savepoint.placementUnsettled
        if let crdt = savepoint.crdt {
            crdtDocument?.restore(crdt)
        }
        _expansionCache = nil
        _revisionCache?.invalidateAll()
        _layoutCache?.invalidateAll()
        _materializedRoots.forgetAll()
        _overrideKeys.removeAll()
        _componentReferrers = nil
        _importCache = nil
    }
}
