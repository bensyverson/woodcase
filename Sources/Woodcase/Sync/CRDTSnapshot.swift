//
//  CRDTSnapshot.swift
//  Woodcase
//

import Foundation

/// A serializable snapshot of all ``CRDTDocument`` state.
///
/// `CRDTDocument` is neither `Sendable` nor `Codable` — it belongs to the isolation
/// domain of the ``EditableDocument`` it shadows — but its fields are individually
/// `Friendly`. `CRDTSnapshot` captures them as a `Sendable` value type that can cross
/// actor boundaries and serialize for network transfer — enabling the "Hot Swap"
/// scenario where a peer joins a live session from another peer's current state.
/// A snapshot travels inside a ``CRDTStateTransfer``, with the donor's document as a
/// value; that and a ``CRDTOperation`` are the only things that travel between peers. The
/// live documents on either end never do.
///
/// ## Usage
///
/// ```swift
/// // Sender
/// let snapshot = crdtDocument.snapshot()
/// let data = try JSONEncoder().encode(snapshot)
/// // ... send data over network ...
///
/// // Receiver
/// let snapshot = try JSONDecoder().decode(CRDTSnapshot.self, from: data)
/// let crdt = try CRDTDocument(from: snapshot, peerID: myPeerID)
/// ```
///
/// A peer joining a live session needs the donor's document with it: see
/// ``CRDTStateTransfer``.
public struct CRDTSnapshot: Friendly {
    /// The peer that created this snapshot.
    public var peerID: PeerID

    /// The fingerprint of the document the snapshotted replica was seeded from — or, for
    /// one made from a snapshot itself, its donor's (``CRDTDocument/seedFingerprint``).
    public var seedFingerprint: SeedFingerprint

    /// The full operation log at snapshot time.
    public var operationLog: OperationLog

    /// Per-node LWW property timestamp maps.
    public var propertyMaps: [String: LWWPropertyMap]

    /// RGA-ordered children lists keyed by parent ID, a page's included, and
    /// `"__root__"` for the order of the pages.
    public var childrenLists: [String: RGAList<String>]

    /// The tree move CRDT state.
    public var treeMove: TreeMoveCRDT

    /// Node IDs that have been deleted (tombstoned).
    public var tombstones: Set<String>

    /// The timestamp of each id's latest winning create or delete: with ``tombstones``,
    /// the per-id existence registers.
    public var existenceTimestamps: [String: Timestamp]

    /// Each container's declared-child-list register
    /// (``CRDTDocument/childListDeclarations``).
    public var childListDeclarations: [String: LWWRegister<EditOperation.UpdateKind.EmptyChildren>]

    /// The header values of every page id ever seen (``CRDTDocument/pageRecords``).
    public var pageRecords: [String: CRDTDocument.PageRecord]

    /// Whether each id names a page or a node (``CRDTDocument/kinds``).
    public var kinds: [String: LWWRegister<CRDTDocument.ElementKind>]

    /// Property writes kept for deleted nodes, by node id and property path, to apply if
    /// a newer create brings the node back.
    public var dormantWrites: [String: [String: CRDTDocument.DormantWrite]]

    /// Timestamps for document-level variable writes.
    public var variableTimestamps: [String: Timestamp]

    /// Timestamps for document-level import writes.
    public var importTimestamps: [String: Timestamp]

    /// Timestamps for document-level theme axis writes.
    public var themeTimestamps: [String: Timestamp]

    /// Timestamps for the document root's own property writes.
    public var documentPropertyTimestamps: [String: Timestamp]

    /// Creates a snapshot with all CRDT state fields.
    ///
    /// `existenceTimestamps`, `dormantWrites` and `childListDeclarations` default to
    /// empty: the state of a replica in which no node has been created, deleted, moved or
    /// declared since the document was loaded.
    public init(
        peerID: PeerID,
        seedFingerprint: SeedFingerprint,
        operationLog: OperationLog,
        propertyMaps: [String: LWWPropertyMap],
        childrenLists: [String: RGAList<String>],
        treeMove: TreeMoveCRDT,
        tombstones: Set<String>,
        variableTimestamps: [String: Timestamp],
        importTimestamps: [String: Timestamp],
        themeTimestamps: [String: Timestamp],
        documentPropertyTimestamps: [String: Timestamp],
        pageRecords: [String: CRDTDocument.PageRecord],
        kinds: [String: LWWRegister<CRDTDocument.ElementKind>],
        existenceTimestamps: [String: Timestamp] = [:],
        dormantWrites: [String: [String: CRDTDocument.DormantWrite]] = [:],
        childListDeclarations: [String: LWWRegister<EditOperation.UpdateKind.EmptyChildren>] = [:]
    ) {
        self.peerID = peerID
        self.seedFingerprint = seedFingerprint
        self.operationLog = operationLog
        self.propertyMaps = propertyMaps
        self.childrenLists = childrenLists
        self.treeMove = treeMove
        self.tombstones = tombstones
        self.existenceTimestamps = existenceTimestamps
        self.dormantWrites = dormantWrites
        self.childListDeclarations = childListDeclarations
        self.variableTimestamps = variableTimestamps
        self.importTimestamps = importTimestamps
        self.themeTimestamps = themeTimestamps
        self.documentPropertyTimestamps = documentPropertyTimestamps
        self.pageRecords = pageRecords
        self.kinds = kinds
    }
}
