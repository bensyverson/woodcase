//
//  DocumentChangeKey+Differences.swift
//  Woodcase
//

import Foundation

extension DocumentChangeKey {
    /// The document-level members that differ between two documents.
    ///
    /// - Parameters:
    ///   - from: The source document.
    ///   - to: The target document.
    /// - Returns: One key per differing variable, import alias, theme axis and root
    ///   extra, plus the whole-value members and the page keys when they differ.
    static func differences(from: EditableDocument, to: EditableDocument) -> Set<DocumentChangeKey> {
        var keys: Set<DocumentChangeKey> = []
        keys.formUnion(entries(from.variables, to.variables).map(DocumentChangeKey.variable))
        keys.formUnion(entries(from.imports, to.imports).map(DocumentChangeKey.importAlias))
        keys.formUnion(entries(from.themes, to.themes).map(DocumentChangeKey.themeAxis))
        keys.formUnion(entries(from.extras.values, to.extras.values).map(DocumentChangeKey.extra))
        if (from.variables == nil) != (to.variables == nil) {
            keys.insert(.declaredTable(.variables))
        }
        if (from.imports == nil) != (to.imports == nil) {
            keys.insert(.declaredTable(.imports))
        }
        if (from.themes == nil) != (to.themes == nil) {
            keys.insert(.declaredTable(.themes))
        }
        if from.fonts != to.fonts {
            keys.insert(.fonts)
        }
        if from.version != to.version {
            keys.insert(.version)
        }
        if from.fileToken != to.fileToken {
            keys.insert(.fileToken)
        }
        keys.formUnion(pageDifferences(from: from.pages, to: to.pages))
        return keys
    }

    /// The page-level keys that differ between two lists of pages: the list itself, each
    /// header present on both sides, and each page's top-level nodes.
    ///
    /// - Parameters:
    ///   - from: The source pages.
    ///   - to: The target pages.
    /// - Returns: The keys.
    static func pageDifferences(from: [EditablePage], to: [EditablePage]) -> Set<DocumentChangeKey> {
        var keys: Set<DocumentChangeKey> = []
        if from.map(\.id) != to.map(\.id) {
            keys.insert(.pageList)
        }
        let old = Dictionary(from.map { ($0.id, $0) }) { first, _ in first }
        let new = Dictionary(to.map { ($0.id, $0) }) { first, _ in first }
        for id in Set(old.keys).union(new.keys) {
            if let before = old[id], let after = new[id], before.header != after.header {
                keys.insert(.page(id))
            }
            if (old[id]?.rootIDs ?? []) != (new[id]?.rootIDs ?? []) {
                keys.insert(.rootOrder(page: id))
            }
        }
        return keys
    }

    /// The keys of two tables whose entries differ, an absent table holding none.
    private static func entries<Value: Equatable>(_ old: [String: Value]?, _ new: [String: Value]?) -> Set<String> {
        let old = old ?? [:]
        let new = new ?? [:]
        return Set(old.keys).union(new.keys).filter { old[$0] != new[$0] }
    }
}

extension DocumentChangeKey {
    /// Whether the key is about the pages and their top-level lists, which a merge
    /// resolves apart from the other document members.
    var isAboutPages: Bool {
        switch self {
        case .rootOrder, .pageList, .page: true
        default: false
        }
    }
}
