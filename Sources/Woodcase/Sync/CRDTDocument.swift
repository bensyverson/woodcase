//
//  CRDTDocument.swift
//  Woodcase
//

import Foundation

/// The CRDT state machine for collaborative editing.
///
/// `CRDTDocument` owns all CRDT metadata — timestamps, LWW property maps,
/// RGA child-ordering lists, and the Kleppmann tree move log. It sits alongside
/// ``EditableDocument`` as a shadow structure: the flat store remains the
/// `@Observable` materialized view that SwiftUI observes, while `CRDTDocument`
/// provides the convergence guarantees.
///
/// ## Two Processing Paths
///
/// - ``processLocal(operation:document:)`` — translates an ``EditOperation``
///   into ``CRDTOperation``s for replication. The app sends these to other peers.
/// - ``processRemote(operation:document:)`` — applies a ``CRDTOperation`` from
///   another peer, resolves conflicts, and returns ``DocumentMutation``s for
///   the flat store.
///
/// ## Ownership Boundary
///
/// Woodcase owns convergence. The consuming app owns persistence and transport:
/// it calls ``pendingOperations(since:)`` to get ops to store/send, and
/// ``processRemote(operation:document:)`` to replay ops from storage or network.
public final class CRDTDocument {
    /// This peer's identifier.
    public let peerID: PeerID

    /// The fingerprint of the document this replica was seeded from: equal on every
    /// replica seeded from an equal document, and carried by a ``CRDTSnapshot`` to a
    /// replica made from one. See <doc:CRDTArchitecture#Seed-Fingerprint>.
    public let seedFingerprint: SeedFingerprint

    /// The operation log (also owns the Lamport clock and vector clock).
    public internal(set) var operationLog: OperationLog

    /// Per-node property timestamp maps for LWW resolution.
    public internal(set) var propertyMaps: [String: LWWPropertyMap]

    /// RGA lists for ordered children. Key is parent ID or `"__root__"` for root order.
    public internal(set) var childrenLists: [String: RGAList<String>]

    /// The tree move CRDT for structural convergence.
    public internal(set) var treeMove: TreeMoveCRDT

    /// Node IDs that have been deleted (tombstoned): the ids whose existence register
    /// last took a delete. See <doc:CRDTArchitecture#Node-Existence>.
    public internal(set) var tombstones: Set<String>

    /// The timestamp of each id's latest winning existence write — the create or delete
    /// that set whether it is in ``tombstones``. An id with none came with the document,
    /// and any create or delete beats it.
    public internal(set) var existenceTimestamps: [String: Timestamp]

    /// Whether each container, holding no children, declares an empty child list: one
    /// last-writer-wins register per container id, written by a create, a move or insert
    /// into the container, and an explicit ``CRDTOperation/DeclareChildren``. A container
    /// with no register keeps the declaration it came with. See
    /// <doc:CRDTArchitecture#Declared-Child-Lists>.
    public internal(set) var childListDeclarations: [String: LWWRegister<EditOperation.UpdateKind.EmptyChildren>]

    /// Property writes kept for deleted nodes, by node id and property path: each one
    /// newer than the node's latest existence write, to apply if a newer create brings
    /// the node back.
    public internal(set) var dormantWrites: [String: [String: DormantWrite]]

    /// Timestamps for document-level variable writes.
    public internal(set) var variableTimestamps: [String: Timestamp]

    /// Timestamps for document-level import writes.
    public internal(set) var importTimestamps: [String: Timestamp]

    /// Timestamps for document-level theme axis writes.
    public internal(set) var themeTimestamps: [String: Timestamp]

    /// Timestamps for the document root's own property writes, by
    /// ``DocumentPropertyCodec`` key.
    public internal(set) var documentPropertyTimestamps: [String: Timestamp]

    /// The header values of every page id ever seen, live or not (see
    /// CRDTDocument+PageRecords).
    public internal(set) var pageRecords: [String: PageRecord]

    /// Whether each id names a page or a node: one last-writer-wins register per id,
    /// written by every create (see CRDTDocument+Kinds).
    public internal(set) var kinds: [String: LWWRegister<ElementKind>]

    /// Remote operations received but not yet applied, by id: part of their causal past
    /// has not arrived. Not replica state — a snapshot does not carry them.
    var held: [Timestamp: CRDTOperation] = [:]

    /// The id of the list that orders the document's pages.
    public static let rootListID = "__root__"

    /// Creates a CRDT document from the current state of an ``EditableDocument``.
    ///
    /// Initializes all CRDT metadata (RGA lists, tree move state, property maps)
    /// from the existing flat store. List positions are stamped with ``PeerID/genesis``
    /// and each child's index in its list; the Lamport clock starts at the latest of
    /// them, so everything the replica makes is newer than what it was seeded with.
    ///
    /// The ``seedFingerprint`` is taken over the document as the flat store holds it
    /// (``EditableDocument/materialize()``), so every replica seeded from an equal
    /// document reports the same one.
    ///
    /// - Parameters:
    ///   - peerID: This peer's unique identifier.
    ///   - document: The editable document to shadow.
    public init(peerID: PeerID, document: EditableDocument) {
        self.peerID = peerID
        seedFingerprint = SeedFingerprint(of: document.materialize())
        operationLog = OperationLog(peerID: peerID)
        propertyMaps = [:]
        childrenLists = [:]
        tombstones = []
        existenceTimestamps = [:]
        childListDeclarations = [:]
        dormantWrites = [:]
        variableTimestamps = [:]
        importTimestamps = [:]
        themeTimestamps = [:]
        documentPropertyTimestamps = [:]
        pageRecords = [:]
        kinds = [:]

        // Build initial parent map for tree move CRDT: a board's parent is its page.
        var initialParentMap: [String: String?] = [:]
        for nodeID in document.nodes.keys {
            initialParentMap[nodeID] = .some(document.parents[nodeID] ?? document.rootPages[nodeID])
            kinds[nodeID] = LWWRegister(value: .node, timestamp: .seed)
        }
        for page in document.pages {
            initialParentMap[page.id] = .some(nil)
            kinds[page.id] = LWWRegister(value: .page, timestamp: .seed)
            pageRecords[page.id] = PageRecord(name: page.name, extras: page.extras, at: .seed)
        }
        treeMove = TreeMoveCRDT(initialParentMap: initialParentMap)

        // Build RGA lists from existing child ordering.
        // Use the genesis peer ID so all replicas share the same position IDs
        // for the initial document state.
        let genesisPeer = PeerID.genesis

        // The pages, and each page's boards.
        func seeded(_ ids: [String]) -> RGAList<String> {
            var list = RGAList<String>()
            var lastPos: PositionID?
            for (i, id) in ids.enumerated() {
                lastPos = list.insert(id, after: lastPos, timestamp: Timestamp(time: UInt64(i), peerID: genesisPeer))
            }
            return list
        }
        childrenLists[Self.rootListID] = seeded(document.pages.map(\.id))
        for page in document.pages {
            childrenLists[page.id] = seeded(page.rootIDs)
        }

        // Children lists for each parent
        for (parentID, childIDs) in document.children {
            var list = RGAList<String>()
            var prevPos: PositionID?
            for (i, childID) in childIDs.enumerated() {
                let ts = Timestamp(time: UInt64(i), peerID: genesisPeer)
                prevPos = list.insert(childID, after: prevPos, timestamp: ts)
            }
            childrenLists[parentID] = list
        }

        // A position made after seeding has to be newer than every seeded one: RGA
        // places the newer of two siblings first, so an older one would land past the
        // seeded sibling it was inserted before.
        let seededTimes = childrenLists.values.flatMap(\.entries).map(\.positionID.timestamp.time)
        operationLog.clock = LamportClock(time: seededTimes.max() ?? 0)

        // Initialize property maps (empty — first edit will record timestamps)
        for nodeID in document.nodes.keys {
            propertyMaps[nodeID] = LWWPropertyMap()
        }
    }

    /// Creates a CRDT document with a pre-built operation log and empty state.
    ///
    /// Used by ``init(from:peerID:)`` to bootstrap from a ``CRDTSnapshot``
    /// without requiring an ``EditableDocument``. The caller is responsible
    /// for populating the remaining state fields after initialization.
    ///
    /// - Parameters:
    ///   - peerID: This peer's unique identifier.
    ///   - seedFingerprint: The fingerprint of the seed the donor's replica began from.
    ///   - bootstrapOperationLog: An existing operation log to adopt.
    init(peerID: PeerID, seedFingerprint: SeedFingerprint, bootstrapOperationLog: OperationLog) {
        self.peerID = peerID
        self.seedFingerprint = seedFingerprint
        operationLog = bootstrapOperationLog
        propertyMaps = [:]
        childrenLists = [:]
        treeMove = TreeMoveCRDT(initialParentMap: [:])
        tombstones = []
        existenceTimestamps = [:]
        childListDeclarations = [:]
        dormantWrites = [:]
        variableTimestamps = [:]
        importTimestamps = [:]
        themeTimestamps = [:]
        documentPropertyTimestamps = [:]
        pageRecords = [:]
        kinds = [:]
    }

    // MARK: - Local operation processing

    /// Translates an ``EditOperation`` into ``CRDTOperation``s for replication.
    ///
    /// Call this when the local user performs an edit. The returned operations
    /// should be sent to other peers for convergence.
    ///
    /// - Parameters:
    ///   - operation: The local edit operation.
    ///   - document: The current flat store (read for diffing).
    /// - Returns: An array of CRDT operations to replicate.
    public func processLocal(operation: EditOperation, document: EditableDocument) -> [CRDTOperation] {
        switch operation {
        case let .insertNode(op):
            processLocalInsert(op, document: document)
        case let .deleteNode(op):
            processLocalDelete(op, document: document)
        case let .moveNode(op):
            processLocalMove(op, document: document)
        case let .updateCommon(op):
            processLocalUpdateCommon(op, document: document)
        case let .updateKind(op):
            processLocalUpdateKind(op, document: document)
        case let .setProperties(op):
            processLocalSetProperties(op, document: document)
        case let .overrideDescendant(op):
            processLocalOverrideDescendant(op, document: document)
        case let .overrideRoot(op):
            processLocalOverrideRoot(op, document: document)
        case .detachRef:
            // Detach is handled by EditableDocument.applyLocalDetachRef() which
            // decomposes it into delete + insert primitives. This path should
            // never be reached in CRDT mode, but returns empty ops defensively.
            []
        case .replaceSubtree:
            // Replace is handled by EditableDocument.applyLocalReplaceSubtree(),
            // which decomposes it into the property and structural primitives both
            // peers already converge on. Defensive for the same reason as detach.
            []
        case let .addVariable(op):
            processLocalSetVariable(name: op.name, variable: op.variable)
        case let .updateVariable(op):
            processLocalSetVariable(name: op.name, variable: op.variable)
        case let .removeVariable(op):
            processLocalRemoveVariable(name: op.name)
        case let .addImport(op):
            processLocalSetImport(alias: op.alias, path: op.path)
        case let .updateImport(op):
            processLocalSetImport(alias: op.alias, path: op.path)
        case let .removeImport(op):
            processLocalRemoveImport(alias: op.alias)
        case let .addThemeAxis(op):
            processLocalSetThemeAxis(name: op.name, options: op.options)
        case let .updateThemeAxis(op):
            processLocalSetThemeAxis(name: op.name, options: op.options)
        case let .removeThemeAxis(op):
            processLocalRemoveThemeAxis(name: op.name)
        case let .setDocumentProperties(op):
            processLocalSetDocumentProperties(op, document: document)
        case let .insertPage(op):
            processLocalInsertPage(op, document: document)
        case .deletePage:
            // Decomposed by ``EditableDocument/applyLocal(_:)``, which ends with
            // ``processLocalDeletePage(_:)``.
            []
        case let .movePage(op):
            processLocalMovePage(op, document: document)
        case let .updatePage(op):
            processLocalUpdatePage(op, document: document)
        }
    }

    /// Applies a remote ``CRDTOperation`` at once and returns mutations for the flat store.
    ///
    /// Returns `nil` if the operation is a no-op (e.g. editing a tombstoned node,
    /// or a tree move that would create a cycle), or if ``validateRemote(_:)`` refuses
    /// it — then nothing is logged or witnessed. Call ``validateRemote(_:)`` first to
    /// learn why.
    ///
    /// This is the raw step: the operation is applied as given, without waiting for its
    /// causal past or checking whether it was applied before. ``EditableDocument``'s
    /// `applyRemote` and a ``DocumentSession`` deliver causally instead (see
    /// ``heldOperations``).
    ///
    /// - Parameters:
    ///   - operation: The remote CRDT operation.
    ///   - document: The current flat store.
    /// - Returns: Mutations to apply, or `nil` if the operation was rejected.
    public func processRemote(operation: CRDTOperation, document: EditableDocument) -> [DocumentMutation]? {
        (try? processValidatedRemote(operation: operation, document: document)) ?? nil
    }

    /// ``processRemote(operation:document:)``, throwing the boundary's refusal rather
    /// than folding it into `nil`.
    ///
    /// - Parameters:
    ///   - operation: The remote CRDT operation.
    ///   - document: The current flat store.
    /// - Returns: Mutations to apply, or `nil` if the CRDT rejected the operation.
    /// - Throws: The ``RemoteInputError`` from ``validateRemote(_:)``.
    func processValidatedRemote(
        operation: CRDTOperation, document: EditableDocument
    ) throws(RemoteInputError) -> [DocumentMutation]? {
        try validateRemote(operation)
        return processDelivered(operation: operation, document: document)
    }

    /// Records a remote operation whose turn has come and applies it to the CRDT state.
    ///
    /// The operation has been through ``validateRemote(_:)``; under causal delivery, its
    /// causal past has been applied.
    ///
    /// - Parameters:
    ///   - operation: The remote CRDT operation.
    ///   - document: The current flat store.
    /// - Returns: Mutations to apply, or `nil` if the CRDT rejected the operation.
    func processDelivered(operation: CRDTOperation, document: EditableDocument) -> [DocumentMutation]? {
        operationLog.appendRemote(operation)

        switch operation.payload {
        case let .setProperty(p):
            return processRemoteSetProperty(p, timestamp: operation.id, document: document)
        case let .listInsert(p):
            return processRemoteListInsert(p)
        case let .listDelete(p):
            return processRemoteListDelete(p)
        case let .listMove(p):
            return processRemoteListMove(p)
        case let .treeMove(p):
            return processRemoteTreeMove(p, timestamp: operation.id, document: document)
        case let .createNode(p):
            return processRemoteCreateNode(p, timestamp: operation.id, document: document)
        case let .deleteNode(p):
            return processRemoteDeleteNode(p, timestamp: operation.id, document: document)
        case let .setVariable(p):
            return processRemoteSetVariable(p, timestamp: operation.id)
        case let .removeVariable(p):
            return processRemoteRemoveVariable(p, timestamp: operation.id)
        case let .setImport(p):
            return processRemoteSetImport(p, timestamp: operation.id)
        case let .removeImport(p):
            return processRemoteRemoveImport(p, timestamp: operation.id)
        case let .setThemeAxis(p):
            return processRemoteSetThemeAxis(p, timestamp: operation.id)
        case let .removeThemeAxis(p):
            return processRemoteRemoveThemeAxis(p, timestamp: operation.id)
        case let .setDocumentProperty(p):
            return processRemoteSetDocumentProperty(p, timestamp: operation.id)
        case let .declareChildren(p):
            return processRemoteDeclareChildren(p, timestamp: operation.id, document: document)
        case let .createPage(p):
            return processRemoteCreatePage(p, timestamp: operation.id, document: document)
        case let .deletePage(p):
            return processRemoteDeletePage(p, timestamp: operation.id, document: document)
        case let .setPageProperty(p):
            return processRemoteSetPageProperty(p, timestamp: operation.id)
        }
    }

    /// Returns pending operations that haven't been seen by the given vector clock.
    ///
    /// - Parameter since: The recipient's vector clock state.
    /// - Returns: Operations to send.
    public func pendingOperations(since: VectorClock) -> [CRDTOperation] {
        operationLog.pending(since: since)
    }
}
