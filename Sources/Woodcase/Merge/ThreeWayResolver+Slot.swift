//
//  ThreeWayResolver+Slot.swift
//  Woodcase
//

import Foundation

extension ThreeWayResolver {
    /// What a node sits under, and so which ordered list holds it: a node's children,
    /// or a page's top-level nodes.
    enum Slot: Friendly {
        /// A container, by id.
        case node(String)
        /// A page, by id.
        case page(String)

        /// The id of the container or page.
        var id: String {
            switch self {
            case let .node(id), let .page(id): id
            }
        }

        /// The parent node's id, or `nil` for a page.
        var parentID: String? {
            guard case let .node(id) = self else { return nil }
            return id
        }

        /// The page's id, or `nil` for a node.
        var pageID: String? {
            guard case let .page(id) = self else { return nil }
            return id
        }
    }
}
