//
//  BatchOperation+PageOps.swift
//  Woodcase
//

import Foundation

public extension BatchOperation {
    /// `{"op":"pageAdd","name":"Parts","at":1,"tag":"parts","rev":…}` — add an empty page.
    ///
    /// `rev` guards the whole document. A later line puts nodes on the page by naming
    /// it, or its `@tag`, as a parent.
    struct PageAddOp: Friendly {
        /// Creates a page add.
        ///
        /// - Parameters:
        ///   - name: The page's name, never blank.
        ///   - at: Its position among the pages, or `nil` to put it last.
        ///   - tag: The tag later lines address the page by.
        ///   - rev: The document revision the caller last observed.
        ///   - guards: Premises to assert at transaction entry. See ``BatchGuard``.
        public init(name: String, at: Int? = nil, tag: String? = nil, rev: String? = nil, guards: [BatchGuard] = []) {
            self.name = name
            self.at = at
            self.tag = tag
            self.rev = rev
            self.guards = guards
        }

        /// The page's name.
        public var name: String
        /// Its position among the pages, or `nil` to put it last.
        public var at: Int?
        /// The tag later lines address the page by.
        public var tag: String?
        /// The document revision the caller last observed.
        public var rev: String?
        /// Premises asserted at transaction entry, before any line of the batch runs.
        public var guards: [BatchGuard]
    }

    /// `{"op":"pageRename","page":"Parts","name":"Library","rev":…}` — rename a page.
    ///
    /// `rev` guards the page.
    struct PageRenameOp: Friendly {
        /// Creates a page rename.
        ///
        /// - Parameters:
        ///   - page: The page, by name or id, or a `@tag`.
        ///   - name: Its new name, never blank.
        ///   - rev: The revision of the page the caller last observed.
        ///   - guards: Premises to assert at transaction entry. See ``BatchGuard``.
        public init(page: NodeAddress, name: String, rev: String? = nil, guards: [BatchGuard] = []) {
            self.page = page
            self.name = name
            self.rev = rev
            self.guards = guards
        }

        /// The page.
        public var page: NodeAddress
        /// Its new name.
        public var name: String
        /// The revision of the page the caller last observed.
        public var rev: String?
        /// Premises asserted at transaction entry, before any line of the batch runs.
        public var guards: [BatchGuard]
    }

    /// `{"op":"pageMv","page":"Parts","at":0,"rev":…}` — move a page among the pages.
    ///
    /// `at` is the page's final position. `rev` guards the page.
    struct PageMoveOp: Friendly {
        /// Creates a page move.
        ///
        /// - Parameters:
        ///   - page: The page, by name or id, or a `@tag`.
        ///   - at: Its final position among the pages.
        ///   - rev: The revision of the page the caller last observed.
        ///   - guards: Premises to assert at transaction entry. See ``BatchGuard``.
        public init(page: NodeAddress, at: Int, rev: String? = nil, guards: [BatchGuard] = []) {
            self.page = page
            self.at = at
            self.rev = rev
            self.guards = guards
        }

        /// The page.
        public var page: NodeAddress
        /// Its final position among the pages.
        public var at: Int
        /// The revision of the page the caller last observed.
        public var rev: String?
        /// Premises asserted at transaction entry, before any line of the batch runs.
        public var guards: [BatchGuard]
    }

    /// `{"op":"pageRm","page":"Parts","detach":true,"rev":…}` — delete a page and every
    /// board on it.
    ///
    /// Refused while a component on the page is used on another one, unless the line says
    /// what to do about it: `"detach": true` or `"moveComponents": true`. `rev` guards
    /// the page.
    struct PageRemoveOp: Friendly {
        /// Creates a page delete.
        ///
        /// - Parameters:
        ///   - page: The page, by name or id, or a `@tag`.
        ///   - components: What to do about components used on other pages.
        ///   - rev: The revision of the page the caller last observed.
        ///   - guards: Premises to assert at transaction entry. See ``BatchGuard``.
        public init(
            page: NodeAddress, components: ComponentDisposition = .refuse, rev: String? = nil,
            guards: [BatchGuard] = []
        ) {
            self.page = page
            self.components = components
            self.rev = rev
            self.guards = guards
        }

        /// The page.
        public var page: NodeAddress
        /// What to do about components used on other pages.
        public var components: ComponentDisposition
        /// The revision of the page the caller last observed.
        public var rev: String?
        /// Premises asserted at transaction entry, before any line of the batch runs.
        public var guards: [BatchGuard]
    }
}
