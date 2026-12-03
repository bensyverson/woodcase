//
//  EditableDocument+ReplaceContents.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Swaps everything the document holds for another document's, in place, so holders
    /// of this instance keep it. Every cache is dropped.
    ///
    /// For a document with no replica: collaborative state would be left describing the
    /// old contents.
    ///
    /// - Parameter source: The document to hold.
    func replaceContents(with source: PenDocument) {
        let fresh = EditableDocument(from: source)
        nodes = fresh.nodes
        children = fresh.children
        parents = fresh.parents
        pages = fresh.pages
        rootPages = fresh.rootPages
        componentRegistry = fresh.componentRegistry
        version = fresh.version
        themes = fresh.themes
        imports = fresh.imports
        variables = fresh.variables
        fileToken = fresh.fileToken
        fonts = fresh.fonts
        extras = fresh.extras
        _expansionCache?.invalidateAll()
        _expansionCache?.componentLoops = nil
        _revisionCache?.invalidateAll()
        _layoutCache?.invalidateAll()
        _overrideKeys.removeAll()
        _materializedRoots.forgetAll()
        _componentReferrers = nil
        _importCache = nil
    }
}
