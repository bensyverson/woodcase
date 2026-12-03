//
//  PasteSite.swift
//  Woodcase
//

import Foundation

/// Where a paste's copied roots go in the target, and how they are positioned there —
/// a ``PasteTarget`` resolved against the document.
struct PasteSite: Friendly {
    /// How the copies are positioned.
    enum Arrangement: Friendly {
        /// As they were copied: canvas coordinates, unchanged.
        case asCopied

        /// In a stack's flow: no coordinates.
        case flow

        /// In a free container, at their offsets in the parents they were copied out of,
        /// or their canvas position in its coordinates — or centered in it when that
        /// misses it.
        case container(id: String)

        /// To the right of a node, top-aligned with it, a gap away.
        case beside(id: String, gap: Double)

        /// Their bounds placed by a corner, exactly, in a free container or on the
        /// canvas (`nil`).
        case corner(Corner, containerID: String?)

        /// In a free container, each at its offset from its own board's corner.
        case boardOffset(containerID: String)

        /// Each back where it came from, on its own.
        case whereCopied(documentID: String?)
    }

    /// What places the copies' bounds, all of them together.
    enum Corner: Friendly {
        /// Their top-left corner on this canvas point.
        case topLeft(PenPoint)

        /// Their center on this canvas point.
        case center(PenPoint)

        /// Their top-left corner at the container's inner top-left.
        case innerTopLeft
    }

    /// One copied root, positioned, with where it is inserted.
    struct Placed: Friendly {
        /// The root, positioned.
        var node: PenNode

        /// The parent it is inserted into, or `nil` for the canvas.
        var parentID: String?

        /// Its index among the parent's children (or the roots), or `nil` to append.
        var index: Int?
    }

    /// The parent every copy is inserted into, or `nil` for the canvas — and for
    /// ``Arrangement/whereCopied(documentID:)``, which picks one per copy.
    var parentID: String?

    /// The index of the first copy among the parent's children (or the roots), or `nil`
    /// to append.
    var index: Int?

    /// How the copies are positioned.
    var arrangement: Arrangement

    /// The instance whose slot the copies land in, when ``parentID`` is the expanded id of
    /// a slot frame or a container in its content; `nil` for a parent the document stores.
    var slot: SlotParent?

    /// The page whose canvas the paste is into: where its roots go, and where a copy
    /// looks for a board to land in. `nil` is the first.
    var page: String?

    /// Resolves a paste target.
    ///
    /// - Parameters:
    ///   - target: Where the paste was asked to go.
    ///   - asked: The page whose canvas the paste is into, or `nil` for the first. A
    ///     target after a root is on that root's page.
    ///   - document: The target document.
    /// ``PasteTarget/inside(containerID:)`` and ``PasteTarget/after(siblingID:)`` also
    /// resolve the expanded id of a node in an instance's slot (``inSlot(inside:in:)``,
    /// ``inSlot(after:in:)``).
    ///
    /// - Throws: ``PasteError/targetNotFound(id:)`` for an id the document does not
    ///   store, ``PasteError/notAContainer(id:)`` for a container that cannot hold
    ///   children, ``PasteError/slotRefused(_:)`` for a node of an instance outside its
    ///   slots.
    init(_ target: PasteTarget, onPage asked: String? = nil, in document: EditableDocument) throws {
        if let asked, document.page(id: asked) == nil {
            throw EditingError.pageNotFound(id: asked)
        }
        try self.init(resolving: target, in: document)
        page = page ?? asked
    }

    /// The page whose canvas the paste is into.
    func canvasPage(in document: EditableDocument) -> String {
        page ?? document.firstPageID
    }

    /// The page what the paste inserts lands on: the page of the parent it goes into, else
    /// the canvas's.
    func landingPage(in document: EditableDocument) -> String {
        (slot?.refID ?? parentID).flatMap(document.pageID(containing:)) ?? canvasPage(in: document)
    }

    /// The site a target names, before the page asked for is considered.
    private init(resolving target: PasteTarget, in document: EditableDocument) throws {
        switch target {
        case .inPlace:
            self.init(parentID: nil, index: nil, arrangement: .asCopied)
        case let .whereCopied(documentID):
            self.init(parentID: nil, index: nil, arrangement: .whereCopied(documentID: documentID))
        case let .inside(id):
            if let site = try Self.inSlot(inside: id, in: document) {
                self = site
                return
            }
            try self.init(into: id, free: .container(id: id), in: document)
        case let .atBoardOffset(id):
            try self.init(into: id, free: .boardOffset(containerID: id), in: document)
        case let .atInnerTopLeft(id):
            try self.init(into: id, free: .corner(.innerTopLeft, containerID: id), in: document)
        case let .at(point, id):
            try self.init(by: .topLeft(point), in: id, of: document)
        case let .centered(point, id):
            try self.init(by: .center(point), in: id, of: document)
        case let .after(id):
            if let site = try Self.inSlot(after: id, in: document) {
                self = site
                return
            }
            guard document.nodes[id] != nil else { throw PasteError.targetNotFound(id: id) }
            guard let parentID = document.parents[id] else {
                let page = document.pageID(containing: id) ?? document.firstPageID
                let roots = document.rootIDs(onPage: page)
                let index = (roots.firstIndex(of: id) ?? roots.count - 1) + 1
                // Named even when it is the first, so a page asked for cannot take the
                // copies away from their sibling.
                self.init(parentID: nil, index: index, arrangement: .beside(id: id, gap: RootOverlap.margin), page: page)
                return
            }
            let index = ((document.children[parentID] ?? []).firstIndex(of: id) ?? 0) + 1
            let inFlow = document.nodes[parentID].map(Self.isStack) ?? false
            self.init(
                parentID: parentID, index: index,
                arrangement: inFlow ? .flow : .beside(id: id, gap: PenClip.besideGap)
            )
        }
    }

    /// Creates a site from its parts.
    init(parentID: String?, index: Int?, arrangement: Arrangement, slot: SlotParent? = nil, page: String? = nil) {
        self.parentID = parentID
        self.index = index
        self.arrangement = arrangement
        self.slot = slot
        self.page = page
    }

    /// A site placed by a corner: in a container, or on the canvas when there is none.
    private init(by corner: Corner, in containerID: String?, of document: EditableDocument) throws {
        guard let containerID else {
            self.init(parentID: nil, index: nil, arrangement: .corner(corner, containerID: nil))
            return
        }
        try self.init(into: containerID, free: .corner(corner, containerID: containerID), in: document)
    }

    /// A site after a container's last child: in its flow when it is a stack, else
    /// arranged as `free` says.
    ///
    /// - Throws: ``PasteError/targetNotFound(id:)``, ``PasteError/notAContainer(id:)``.
    private init(into id: String, free: Arrangement, in document: EditableDocument) throws {
        guard let container = document.nodes[id] else { throw PasteError.targetNotFound(id: id) }
        guard Self.isContainer(container) else { throw PasteError.notAContainer(id: id) }
        self.init(parentID: id, index: nil, arrangement: Self.isStack(container) ? .flow : free)
    }

    /// Whether a node can hold pasted children: a frame or a group.
    static func isContainer(_ node: PenNode) -> Bool {
        switch node.kind {
        case .frame, .group: true
        default: false
        }
    }

    /// Whether a node lays its children out itself: a frame whose layout is not `none`
    /// (a frame that says nothing is horizontal).
    static func isStack(_ node: PenNode) -> Bool {
        guard case let .frame(data) = node.kind else { return false }
        return (data.layout ?? .horizontal) != .none
    }
}
