//
//  EditableDocument.swift
//  Woodcase
//

import Foundation
import Observation

/// A mutable, flat-store representation of a .pen document for editing.
///
/// `EditableDocument` decomposes a ``PenDocument``'s tree into a flat dictionary of
/// nodes with a separate structure map (parent/child relationships). This makes
/// structural operations (insert, delete, move) efficient and straightforward.
///
/// The document can be materialized back into a ``PenDocument`` at any time via
/// ``materialize()``, preserving full round-trip fidelity with the original.
///
/// ## Flat Store
///
/// Nodes are stored in ``nodes`` with their children stripped to `nil`. The tree
/// structure is maintained by three maps:
/// - ``children``: parent ID → ordered child IDs
/// - ``parents``: child ID → parent ID
/// - ``pages``: the document's pages, each with the ordered IDs of its top-level nodes
///
/// ## Usage
///
/// ```swift
/// let document = try PenParser.parse(jsonData)
/// let editable = EditableDocument(from: document)
///
/// // Apply operations...
/// try editable.apply(.insertNode(EditOperation.InsertNode(node: newNode, parentID: "frame1", pageID: nil)))
///
/// // Convert back to PenDocument for rendering
/// let updated = editable.materialize()
/// ```
///
/// ## Isolation
///
/// `EditableDocument` is **non-isolated and not `Sendable`**: it is owned by whoever
/// creates it, on whatever actor they chose. A SwiftUI editor makes one on the main
/// actor, a CLI verb makes one on its main entry point, a script host makes one
/// wherever it is called from — none of them annotates anything. What keeps that safe
/// is the missing `Sendable` conformance: the compiler refuses to let a document, its
/// caches, its ``ActivityRecorder`` or its ``CRDTDocument`` cross an isolation
/// boundary, so no two domains can ever hold the same one.
///
/// What *does* cross a boundary is a value: a ``PenDocument`` from ``materialize()``,
/// a ``CRDTOperation`` from ``applyLocal(_:)`` on its way to a peer, a
/// ``CRDTSnapshot``, an ``ActivityEvent``. Each of those is `Friendly`, and each is
/// the thing to send when the other side lives elsewhere.
@Observable
public final class EditableDocument {
    /// All nodes in the document, keyed by ID, with children stripped to `nil`.
    public internal(set) var nodes: [String: PenNode] {
        didSet { _pageSegments = nil }
    }

    /// Ordered child IDs for each container node that declares a children array.
    ///
    /// An entry may be empty: a container written with `"children": []`, or one whose
    /// last child was moved or deleted, keeps an empty list here, so it materializes
    /// with the empty array rather than without the key. A container that never
    /// declared children has no entry.
    public internal(set) var children: [String: [String]]

    /// Parent ID for each non-root node.
    public internal(set) var parents: [String: String] {
        didSet { _pageSegments = nil }
    }

    /// The document's pages, in order, each naming its top-level nodes. Never empty.
    ///
    /// ``nodes``, ``children``, ``parents`` and ``componentRegistry`` cover every page.
    public internal(set) var pages: [EditablePage] {
        didSet { _pageSegments = nil }
    }

    /// The page each top-level node is on, by node id: an index over ``pages``.
    var rootPages: [String: String] = [:] {
        didSet { _pageSegments = nil }
    }

    /// The .pen format version string, as ``PenDocument/version`` reported it: a
    /// newer minor's declared version survives every edit, and no writer accepts it.
    public var version: String

    /// Theme dimensions. Each key is a theme axis, value is an array of options.
    public var themes: [String: [String]]?

    /// Import aliases mapping to file paths or URLs.
    public var imports: [String: String]? {
        // Assigned directly, no operation runs to drop what was read through them.
        didSet { _overrideKeys.removeAll() }
    }

    /// Variable definitions, keyed by variable name.
    public var variables: [String: PenVariable]?

    /// The per-save token the format's own editor stamps on the file this document came from.
    ///
    /// Carried verbatim so ``materialize()`` round-trips it, exactly like
    /// ``version`` and ``imports``. Editing never reads it and never generates
    /// one — the editor replaces it on its next save.
    public var fileToken: String?

    /// The font files the document declares, carried verbatim so ``materialize()``
    /// writes them back. See ``PenDocument/fonts``.
    public var fonts: [PenFontDeclaration]?

    /// Root keys the file wrote that the model does not claim, carried verbatim so
    /// ``materialize()`` writes them back. Nothing edits them. See ``PenExtras``.
    public var extras: PenExtras

    /// Index of reusable component nodes, keyed by node ID.
    ///
    /// Automatically maintained as nodes are inserted, updated, or deleted.
    /// Only nodes with `common.reusable == true` appear in this registry.
    public internal(set) var componentRegistry: [String: PenNode] = [:]

    /// Called after remote CRDT operations have been applied and reconciled.
    ///
    /// This fires once per `applyRemote` call (even for batch operations).
    /// It does NOT fire for local edits (the caller observes those directly).
    /// Use this to trigger pipeline re-runs when remote peers modify the document.
    ///
    /// The closure is deliberately *not* `@Sendable` and carries no global actor. It is
    /// called synchronously, from inside `applyRemote`, in the isolation domain that
    /// owns the document — so it may touch that owner's state directly, which is the
    /// whole point of a change hook on a view model. The isolation boundary sits one
    /// step earlier, where the peer's ``CRDTOperation`` — a `Sendable` value — arrives
    /// from wherever that peer lives.
    public var onRemoteChange: (() -> Void)?

    /// Backing storage for the expansion cache.
    var _expansionCache: ExpansionCache?

    /// Backing storage for the layout cache.
    var _layoutCache: LayoutCache?

    /// Backing storage for the revision cache.
    var _revisionCache: RevisionCache?

    /// Each page's path segment, as ``pagePathSegments()`` last read them; `nil` once a
    /// node or a page has changed since.
    @ObservationIgnored
    var _pageSegments: [String: String]?

    /// The top-level trees the last snapshot built, shared with the next one wherever no
    /// edit has touched them since.
    let _materializedRoots = MaterializedRootCache()

    /// The override-key resolvers built since the last edit.
    let _overrideKeys = OverrideKeyResolverCache()

    /// Backing storage for ``componentReferrers``, built the first time an edit has a
    /// warm cache to scope.
    var _componentReferrers: ComponentReferrers?

    /// What settling local edits against the CRDT wrote beyond their operations, as it
    /// was before: the children peers had put in a container the edit brought back. A
    /// session empties it before an operation and reads it after
    /// (``settleLocalEdit(_:)``).
    var _localSettlement = FlatStoreJournal()

    /// Whose write is being judged — an author's, except while
    /// ``replayingSettledState(_:)`` runs.
    var _writePolicy = WritePolicy.authored

    /// Backing storage for ``readContext``: what the document was read with, never
    /// written back.
    var _readContext: PenReadContext = .none

    /// Names this document together with the ``readContext`` it holds, unique in the
    /// process: a fresh serial is drawn for every document and on every assignment of
    /// ``readContext``. A ``SettledTree`` reuses its pieces only for the serial it was
    /// settled under, since the libraries and the font resolver are inputs no revision
    /// covers.
    var _readContextSerial = EditableDocument.nextReadContextSerial()

    /// The imported definitions and their flat store, built on first use and dropped
    /// whenever ``readContext`` changes. Keyed by the `imports` table it was built for,
    /// so an import edit rebuilds it on the next read.
    var _importCache: ImportedComponentStore?

    /// The CRDT document for collaborative editing, or `nil` if not in collaborative mode.
    ///
    /// Set when the document is created with ``init(from:peerID:)``. When non-nil,
    /// use ``applyLocal(_:)`` and ``applyRemote(_:)-(CRDTOperation)`` instead of ``apply(_:)``
    /// to keep the CRDT state synchronized.
    public internal(set) var crdtDocument: CRDTDocument?

    /// Creates an editable document by flattening a ``PenDocument`` into the flat store.
    ///
    /// - Parameter document: The source document to flatten.
    public init(from document: PenDocument) {
        nodes = [:]
        children = [:]
        parents = [:]
        pages = []
        version = document.version
        themes = document.themes
        imports = document.imports
        variables = document.variables
        fileToken = document.fileToken
        fonts = document.fonts
        extras = document.extras
        flatten(document.pages)

        populateComponentRegistry()
    }

    /// Creates an editable document in collaborative mode with CRDT support.
    ///
    /// The document functions identically to one created with ``init(from:)``,
    /// but also initializes a ``CRDTDocument`` for conflict-free replicated editing.
    /// Use ``applyLocal(_:)`` and ``applyRemote(_:)-(CRDTOperation)`` to keep CRDT state in sync.
    ///
    /// A document holding a page or a node under ``CRDTDocument/rootListID`` cannot be
    /// shared: ``applyLocal(_:)`` refuses every edit of it and ``stateTransfer()`` gives
    /// none.
    ///
    /// - Parameters:
    ///   - document: The source document to flatten.
    ///   - peerID: This peer's unique identifier for the collaborative session.
    public init(from document: PenDocument, peerID: PeerID) {
        nodes = [:]
        children = [:]
        parents = [:]
        pages = []
        version = document.version
        themes = document.themes
        imports = document.imports
        variables = document.variables
        fileToken = document.fileToken
        fonts = document.fonts
        extras = document.extras
        flatten(document.pages)

        populateComponentRegistry()
        crdtDocument = CRDTDocument(peerID: peerID, document: self)
    }

    /// Reconstructs a ``PenDocument`` from the flat store.
    ///
    /// The materialized document is structurally identical to the original
    /// (assuming no edits have been made), preserving node order, nesting,
    /// and all document metadata.
    ///
    /// - Returns: A fully reconstructed `PenDocument`.
    public func materialize() -> PenDocument {
        Self.buildDocument(from: FlatStoreSnapshot(
            nodes: nodes, children: children, pages: pages,
            version: version, themes: themes, imports: imports, variables: variables,
            fileToken: fileToken, fonts: fonts, extras: extras
        ))
    }

    /// Reconstructs a ``PenDocument`` from the flat store, performing the
    /// expensive tree reconstruction off the owner's isolation.
    ///
    /// Copying the CoW value-type dictionaries happens where the document lives and is
    /// near-instant; the tree walk then runs on a detached task, so an owner that is a
    /// UI actor is free while it happens. ``materialize()`` is the synchronous form, and
    /// builds every tree afresh.
    ///
    /// Each snapshot shares the tree of every top-level node no edit has touched since
    /// the snapshot before: the same value, holding the same storage, so comparing it
    /// with the last one's is as cheap as comparing its top node, and only the touched
    /// top-level nodes are built. The document is equal to ``materialize()``'s either
    /// way. See ``MaterializedRootCache``.
    ///
    /// An overlay draws the document with some stored nodes swapped for others — an
    /// editor's preview of edits it has not committed (``previewNodes(for:)``) — and
    /// changes nothing in the document. The top-level nodes holding an overlaid node are
    /// built afresh and not shared with any later snapshot.
    ///
    /// - Parameters:
    ///   - overlay: Stored nodes to draw in place of the ones with the same ids, as
    ///     ``previewNodes(for:)`` returns them; inline children are ignored, and an id
    ///     the store does not hold is passed over. Empty by default.
    ///   - isolation: The actor the caller runs on, filled in by `#isolation`.
    ///     It is what lets the snapshot be taken without hopping, whichever actor owns
    ///     the document.
    /// - Returns: A fully reconstructed `PenDocument`.
    public func materializeSnapshot(
        overlaying overlay: [String: PenNode] = [:],
        isolation _: isolated (any Actor)? = #isolation
    ) async -> PenDocument {
        let plan = beginSnapshot(overlaying: overlay)
        let result = await Self.buildOffActor(plan)
        finishSnapshot(plan, built: result.built)
        return result.document
    }

    /// Runs ``SnapshotPlan/build()`` on a detached task, off whatever actor asked for it.
    ///
    /// A free function rather than the `Task.detached` written inline: Swift 6.3.3's
    /// region-based isolation checker refuses `Task.detached` inside a function that
    /// takes an `isolated (any Actor)?` parameter, with *"pattern that the region-based
    /// isolation checker does not understand how to check. Please file a bug"*.
    /// The plan is `Sendable`, so hoisting the detach one call out is only a
    /// workaround for the diagnostic and changes nothing about what runs where.
    ///
    /// The overlay is applied on the detached task too, so the copy of the store it
    /// makes costs the owner nothing.
    ///
    /// - Parameter plan: What the snapshot read (``beginSnapshot(overlaying:)``).
    /// - Returns: The document, and the trees built that may be kept.
    private nonisolated static func buildOffActor(
        _ plan: SnapshotPlan
    ) async -> (document: PenDocument, built: [String: PenNode]) {
        await Task.detached {
            plan.build()
        }.value
    }

    /// Reconstructs a single subtree from the flat store.
    ///
    /// - Parameter rootID: The ID of the subtree root node.
    /// - Returns: The fully reconstructed node with all descendants.
    /// - Throws: ``EditingError/nodeNotFound(id:)`` if the ID doesn't exist.
    public func materializeSubtree(rootID: String) throws -> PenNode {
        let snapshot = FlatStoreSnapshot(
            nodes: nodes, children: children, pages: pages,
            version: version, themes: themes, imports: imports, variables: variables,
            fileToken: fileToken, fonts: fonts, extras: extras
        )
        guard let node = Self.materializeNodes([rootID], from: snapshot).first else {
            throw EditingError.nodeNotFound(id: rootID)
        }
        return node
    }

    // MARK: - Private

    /// Adds a document's pages to the flat store, every node stripped of its inline
    /// children. A document with no page gets the one Pen would make.
    private func flatten(_ source: [PenPage]) {
        for page in source.isEmpty ? [PenPage()] : source {
            pages.append(EditablePage(
                id: page.id, name: page.name, extras: page.extras, rootIDs: page.children.map(\.id)
            ))
            for root in page.children {
                rootPages[root.id] = page.id
                flattenSubtree(root, parentID: nil)
            }
        }
    }

    /// Writes a subtree into the flat store, every node stripped of its inline children,
    /// keeping the difference between a container that declares no children and one that
    /// declares an empty list — see ``PenNode/Kind/declaredChildIDs``. That is what lets
    /// an `add` and an undo of a delete round-trip the file's bytes rather than an
    /// equivalent tree. The root's place in its parent's list, or in its page's, is the
    /// caller's to record.
    ///
    /// Pre-order from a work list rather than by recursion: a debug build reserved
    /// 3.7 KB a level here, and a deep tree overflowed a Swift task's stack
    /// (`project/2026-09-26-debug-stack-depth.md`).
    ///
    /// - Parameters:
    ///   - root: The subtree to write.
    ///   - parentID: The node the root sits under, or `nil` for a top-level node.
    func flattenSubtree(_ root: PenNode, parentID: String?) {
        var pending: [(node: PenNode, parentID: String?)] = [(root, parentID)]
        while let (node, parentID) = pending.popLast() {
            nodes[node.id] = PenNode(
                id: node.id, common: node.common, kind: node.kind.withEmptyChildren(), extras: node.extras
            ).inStoredForm()
            if let parentID {
                parents[node.id] = parentID
            }
            // Store an entry even for an empty array, to tell `children: []` from
            // `children: nil` when materializing.
            if let declared = node.kind.declaredChildIDs {
                children[node.id] = declared
            }
            pending.append(contentsOf: node.kind.inlineChildren.reversed().map { ($0, node.id) })
        }
    }

    /// A CoW snapshot of the flat store's value-type dictionaries.
    struct FlatStoreSnapshot {
        var nodes: [String: PenNode]
        let children: [String: [String]]
        let pages: [EditablePage]
        let version: String
        let themes: [String: [String]]?
        let imports: [String: String]?
        let variables: [String: PenVariable]?
        let fileToken: String?
        let fonts: [PenFontDeclaration]?
        let extras: PenExtras

        /// The snapshot with each stored node `overlay` names swapped for its entry,
        /// stripped of inline children as the store keeps them, so the structure maps
        /// still decide every child. An entry naming no stored node is ignored.
        ///
        /// - Parameter overlay: The nodes to swap in, by id.
        /// - Returns: The overlaid snapshot.
        func overlaying(_ overlay: [String: PenNode]) -> FlatStoreSnapshot {
            var result = self
            for (id, node) in overlay where nodes[id] != nil {
                result.nodes[id] = PenNode(
                    id: id, common: node.common, kind: node.kind.withEmptyChildren(), extras: node.extras
                )
            }
            return result
        }
    }
}
