//
//  EditableDocument+ConnectorPages.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// The pages a stored connector's ends are on, other than its own: the pages it
    /// reaches for and so draws nothing.
    ///
    /// An end is on the page of the stored node its path starts with. An end naming no
    /// node is broken rather than on another page, and is not counted.
    ///
    /// - Parameter id: The connector.
    /// - Returns: The pages in the order of the ends, each once; empty for a connector
    ///   whose ends are on its page, and for anything that is no connector.
    func foreignEndPageIDs(ofConnector id: String) -> [String] {
        guard case let .connection(data) = node(id: id)?.kind, let own = pageID(containing: id) else { return [] }
        let ends = [data.source.path, data.target.path].compactMap { path -> String? in
            let first = String(path.prefix { $0 != NodeAddress.separator })
            return pageID(containing: first)
        }
        return ends.reduce(into: []) { found, page in
            if page != own, !found.contains(page) {
                found.append(page)
            }
        }
    }
}
