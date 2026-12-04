# CRDT Architecture

Convergent data types that enable real-time collaborative editing of .pen documents.

## Overview

Woodcase's sync layer uses Conflict-free Replicated Data Types (CRDTs) to enable
multiple peers to edit the same document concurrently without a central server. Each
peer maintains a local ``CRDTDocument`` alongside its ``EditableDocument``. The CRDT
layer translates local edits into replicable operations and merges remote operations
into the local state — guaranteeing that all peers converge to the same document,
regardless of operation order or network topology.

### Architecture at a Glance

```
Local edit → EditableDocument.applyLocal(_:)
           → validate — refuses here, before anything is logged
           → CRDTDocument.processLocal(operation:document:)
           → [CRDTOperation]  ← send to peers

Remote op  → EditableDocument.applyRemote(_:)
           → CRDTDocument.processRemote(operation:document:)
           → [DocumentMutation] → applied to flat store
```

The ``EditableDocument`` flat store remains the materialized view that your app
observes and renders. The ``CRDTDocument`` is a shadow structure that owns all
convergence metadata.

### Clock Primitives

Every operation receives a unique ``Timestamp`` composed of a ``LamportClock``
counter and a ``PeerID``. The Lamport clock ensures causal ordering: each peer
increments its clock on every local operation and merges the maximum on every
remote operation. When two timestamps have the same counter, the ``PeerID``
breaks the tie deterministically.

A ``VectorClock`` tracks per-peer progress: its entry for a peer is the Lamport time of
the latest of that peer's operations this replica has applied. Each operation carries
the clock as it stood before the operation — its ``CRDTOperation/dependencies``, its
causal past — which is what causal delivery waits on. Because entries are Lamport times,
a clock answers for an operation id directly (``VectorClock/covers(_:)``), which is the
comparison the multiplayer relay makes with the op ids it can see.

### LWW Registers and Property Maps

Scalar properties (name, opacity, width, fill color) use Last-Writer-Wins (LWW)
semantics via ``LWWRegister``. Each register stores a value and the ``Timestamp``
of the write that produced it. A later write wins; ties are broken by peer ID.

``LWWPropertyMap`` groups per-node registers into a single map keyed by property
path (e.g. `"common.name"`, `"kind.width"`). When a remote `setProperty` operation
arrives, the map compares timestamps and either accepts or discards the update.

A node's ``PenExtras`` — the keys its file carried that the model does not claim — are
one more register in the same map, under the reserved path
``CRDTDocument/extrasProperty`` (`"extras"`), holding the whole set. They arrive with the
node in its `createNode`; after that a local write is either a replace, which gives the
node its replacement's extras, or a `setProperties` naming `extras.<key>` paths, which
replicates as one write of the patched register — never key by key, because a per-key
write racing a whole-register one would leave peers disagreeing on which won. The
register's path has no `common.`/`kind.` prefix, so no edit verb can name it.

The register is per node, so two peers editing *different* extras of one node
concurrently keep only the later peer's set. Extras are rarely edited at all — a three-way
merge or an undo is the only writer — so per-key registers are not worth a second
granularity the replacement path would have to reconcile with.

A node's `common.metadata` goes the other way: it replicates **per entry**, and never as
the whole object. Each top-level key is a register, and so is each key under the
Woodcase namespace (`common.metadata.type`, `common.metadata.woodcase.stage`); a local
metadata change — a `set` folds to a whole-object write — is sent as one write per entry
that changed (``NodePropertyCodec/metadataEntryWrites(from:to:)``), so two peers changing
one note's stage and its state both keep their edit, and no whole-object write exists to
race an entry write. See <doc:PenMetadataNamespace>.

An instance's overrides replicate **per key** too. Each key of a descendant's override
is its own register under `kind.descendants.<descendant>.<key>`, and each root-override
key under `kind.rootOverrides.<key>`, segments escaped as metadata entry keys are. An
override can hold JSON `null` (it clears that key on the instance), so a present value
travels wrapped as `{"value": …}` and `null` means the key is gone; a descendant left with
no keys, and an emptied map, are removed. Every local write of the maps — an override, a
root override, an `updateKind`, or a `setProperties` naming `kind.descendants` or
`kind.rootOverrides` — is sent as the entries it changed, never as a whole map, so two
people overriding different keys of one instance both keep theirs
(`CRDTOverrideKeyTests`). A raw ``EditOperation/OverrideRoot`` naming a Woodcase-owned key
(`kind.strokeDash`, `common.locked`) is stored on the ref's own `metadata.woodcase`, not
among its root overrides, so it replicates as those metadata entries, sorted by path,
followed by the root-override entries for the rest.

**Text content is last-writer-wins per node.** A text node's content is one register, so
two people typing in the same text node at once keep only the later one's text. That is
acceptable for now: a character-level text CRDT is a larger piece of work than any
current need.

A local `setProperties` is resolved, and its writes emitted, in one order on every peer:
broadest storage first, ties by path (``EditOperation/SetProperties/orderedProperties``;
<doc:EditingDocuments> has the rule). Its keys can share storage — `common.metadata`
beside `note.fontSize` — so the patch's own dictionary order, which is hash order seeded
per process, would let two peers resolve one patch to different nodes. A replica receiving
the writes holds no map to order: each `setProperty` names one path, carries the value the
sender resolved, and is applied in the order the log delivers it.

### RGA Lists

Child ordering within a parent uses a Replicated Growable Array (``RGAList``).
Each element is assigned a ``PositionID`` (derived from its insertion timestamp)
that is stable across replicas. Deletions are tombstones — the entry is marked
deleted but retained so that concurrent inserts relative to that position still
resolve correctly.

When two peers insert after the same predecessor concurrently, the entry with
the higher ``PositionID`` appears first (leftmost), producing deterministic
interleaving on all replicas.

Moves within or between lists are handled atomically: a single
``CRDTOperation/Payload/listMove(_:)`` tombstones the entry in the source list
and inserts it in the target list, carrying both the original ``PositionID``
(for lookup) and a new position timestamp (for ordering at the destination).

**A local edit places by sibling, not by list index.** A list's live entries are not the
flat store's children: concurrent moves leave a node entries in several lists, or several
in one, and a node that fell to the root when its parent was deleted has none in the root
list and reads after every node that does. So a local insert, move or retype goes after
the entry of the sibling the author sees before it, and gives an entry
(``CRDTOperation/Payload/listInsert(_:)``) to any such sibling that has none — which is
not a change to that sibling's place, and is not stamped as one on a
``CommittedChange``. A local move tombstones every entry the node holds, in the one
``CRDTOperation/Payload/listMove(_:)`` and a ``CRDTOperation/Payload/listDelete(_:)``
for each other. The operations and the snapshot keep their formats.

**The seed is in the clock.** A replica's Lamport clock starts at the latest genesis
position it was seeded with, so every position it makes is newer than every seeded one;
an older one would be read after the seeded sibling it was inserted before.

### Kleppmann Tree Move

Structural reparenting — moving a node from one parent to another — uses the
Kleppmann tree move algorithm via ``TreeMoveCRDT``. Each move operation records
the node, the new parent, and a timestamp. The CRDT maintains a total-ordered
log of all moves and replays the log to compute the current parent map.

Cycle detection is built in: if applying a move would create a cycle in the tree
(e.g. moving a parent under its own descendant), the move is silently rejected
during replay. Because all replicas process the same log, they all reject the
same moves and converge on the same acyclic tree.

**The flat store is a forest after every mutation.**
``EditableDocument/applyRemote(_:)`` applies a batch one operation at a time, and
every observer that runs between two mutations sees the store as it stands: the
expansion cache's invalidation rule walks it in a `defer` on every one. So no mutation
may leave a loop behind, even one a later mutation would open:

- a tree move links the nodes it re-places shallowest first in the new tree, so each
  finds its new ancestors in place;
- a parent link that would still close a loop leaves the node at the root, for the
  reconciliation to place;
- a list write keeps only the ids whose parent link names that list, each once, since a
  replicated list holds entries for nodes the tree placed elsewhere — among them a move
  the tree refused.

Walks over `parents` and `children` also stop at an id they have already seen. One that
trusted the chain grew an array until the process was killed for it, with no summary and
no crash report — see `project/2026-08-30-suite-stability.md`.

**A move the tree would refuse is refused at the author.** The tree still links a node
through a container a collaborator deleted, though the document shows it at the root, so
a move can loop in the tree and nowhere else. ``EditableDocument/applyLocal(_:)``
refuses it with ``EditingError/wouldCreateReplicatedCycle(nodeID:targetParentID:)``
before anything is logged; applied, the author would hold it alone.

### Node Existence

Whether a node exists is a last-writer-wins register per id. A
``CRDTOperation/Payload/createNode(_:)`` writes "alive", a
``CRDTOperation/Payload/deleteNode(_:)`` writes "deleted", and the newer of them wins
whatever order they arrive in. The register's value is membership in
``CRDTDocument/tombstones``; its timestamp is ``CRDTDocument/existenceTimestamps``. A node
that came with the document has never been written, so any create or delete beats it.

This is what makes a delete undoable among collaborators. Undo of a delete creates the node
again under its own id; that create is newer than the delete, so every peer brings the node
back — where the undo put it, by the create's tree move and list insert like any other
insert. A peer that deleted the same node concurrently removes it everywhere only if its
delete is the newer write. A deleted id stays deleted under a property write: only a create
brings a node back.

A create writes every property of the node it carries, so its timestamp is also the floor of
the node's property registers: a concurrent write older than the create that brought the
node back loses to it, even on a peer where it arrives afterwards. Writes *newer* than a
node's latest existence write are never lost to a delete. Those that arrive while the node
is deleted, and those the node held when a delete removed it, are kept as
``CRDTDocument/dormantWrites``; a newer create applies each kept write newer than itself on
top of what it carries, so every register still resolves by its own timestamp. A write older
than the latest existence write is dropped, since any create that could bring the node back
is newer still. Every create's tree move is taken, winning or not, so the tree sees the same
moves on every replica.

A create may bring the node back as another type (see Replacing a node under its own id)
that cannot take a write: a width on a group. Such a write — kept already, or arriving
while the node has that type — stays dormant until a type that can take it returns, so
the order a replica hears of the write and the types in does not matter.

**A revived container takes back its children on the author too.** A local edit that
brings a container back — an undone delete, a retype from a leaf — finds the children
peers put in it while it was gone, which read at the root meanwhile.
``EditableDocument/applyLocal(_:)`` settles what the edit placed against the CRDT as soon
as it applies, so the author moves them in exactly as its peers do. A session reports
that in the change's invalidation, and its undo treats them as their authors' work
(<doc:Session>).

> Ben ruled this design on 2026-10-25 (session 52, leaf Re3ipI), over refusing to create a
> deleted id again — which breaks undo of a delete and id-keeping replaces — and over
> reviving without keeping writes, which a concurrent write can still make diverge. See
> `project/2026-10-04-document-session-design.md`.

### Declared Child Lists

A container holding no children can write `"children": []` or leave the key out, and the
.pen file keeps the difference: a file round-trips to the bytes it arrived as. So whether an
empty container declares its list is replicated state, a last-writer-wins register per
container in ``CRDTDocument/childListDeclarations``. These operations write it:

- A ``CRDTOperation/Payload/createNode(_:)`` writes its own node's declaration. Its payload
  keeps `"children": []` for a container that declares a list, stripped of the child nodes,
  which arrive as creates of their own. It also writes "declared" for the parent it
  lands in.
- A ``CRDTOperation/Payload/treeMove(_:)`` writes "declared" for the parent it names, whether
  or not the move wins. A child's arrival declares a list in the flat store, so every
  replica that sees the move declares it too, even one where the move lost.
- A ``CRDTOperation/Payload/declareChildren(_:)`` writes either value. A local `updateKind`
  sends one when its ``EditOperation/UpdateKind/emptyChildren`` takes effect, which is only
  on a container holding no children. A retype is a replacement (below), whose create
  writes the node's declaration afresh — "absent" for a leaf — so a later retype back to
  a container finds no declaration left on any replica. So does the `updateKind` a three-way merge uses to
  give a kept container the declaration its merge chose.

A child leaving writes nothing: an emptied list keeps whatever its register holds. A
container no operation has written keeps the declaration it came with. When a list is empty,
every replica reads the declaration the same way: the remote reconciliation, the
whole-document pass, and a local edit that empties a list (which may have been undeclared,
by a collaborator's newer write, while it still held children). A register's value
reaches the flat store as ``DocumentMutation/declareChildren(nodeID:emptyChildren:)``,
which changes only an empty container. The registers travel in a ``CRDTSnapshot``.

> Found by Penumbra's CRDT stress test (issues mjLkmr and 0Iml6i, 2026-10-29). Before
> this, an insert's payload dropped the declaration, `emptyChildren` never replicated, and
> an emptied list stayed declared on any replica that had held a child in it. So a merge
> that lost a move into an empty frame declared that frame on the merging peer alone.

> Fixed 2026-10-29 (issue z3B2wU): a type change now replicates as a replacement —
> see Replacing a node under its own id, below. The correction that follows describes
> the gap as it stood.
>
> Correction (2026-10-29, leaf 1J3Zbr's follow-up): **a node's type change does not
> replicate at all.** A local `updateKind` that changes the kind's case sends its
> `kind.type` register as `null` — `kind.type` is not a ``NodePropertyCodec`` path — and a
> peer ignores the write, so the peer keeps the old type, and the writes the retype sends
> for every key of either kind land on it wherever its vocabulary has that key. A
> `replaceSubtree` that changes the type is written as such an `updateKind` and has the
> same gap. The "absent" a retype to a leaf
> sends does replicate, so the sentence above about retyping back holds only for the
> declaration, not for the type. Pinned by `CollaborativeDeclaredChildrenTests`
> (`loneRetypeReplicates`, `retypeConcurrentWithInsertConverges`, as known issues). A
> concurrent insert into a container a peer retyped to a leaf also leaves the child out
> of the retyping peer's file.

> Ruling (Ben, 2026-10-29, issue z3B2wU): **a type change replicates as a replacement** —
> the old node's delete and a new node's insert under the same id — not as a replicated
> type register. Concurrent edits of the old node, and children inserted into a
> container that became a leaf, then follow the existing delete-versus-edit rule
> (Node Existence). Penumbra offers no command that changes a type; it arrives from a
> batch `replace` or an agent's write of the file. The design still to settle is how an
> id lives again after its delete (likely a generation per node identity). Settled the
> same day: no new generation is needed — the existence register's timestamp is one
> (below).

#### Replacing a node under its own id

A local `updateKind` that changes the kind's case — directly, or as the kind write a
`replaceSubtree` decomposes into — is sent as a replacement of that one node:

1. a ``CRDTOperation/Payload/deleteNode(_:)`` for the node alone, never its descendants,
   with a ``CRDTOperation/Payload/listDelete(_:)`` for each of its live list entries;
2. a ``CRDTOperation/Payload/createNode(_:)`` carrying the node as it now is — its common
   data, its new kind and its extras, child nodes stripped as any create strips them —
   under the same parent;
3. a ``CRDTOperation/Payload/listInsert(_:)`` putting it back at the index it held.

**The generation is the existence register.** An id that lives again after its delete is
told apart from the deleted one by the timestamp of the create that brought it back,
which ``CRDTDocument/existenceTimestamps`` already holds and ``CRDTSnapshot`` already
carries — the same register that lets an undone delete come back (Node Existence). No
counter is added, and no operation names a generation: an operation addressed to the
node is judged by its own timestamp against that register, exactly as a write racing a
delete and its undo is today.

**A late edit to the old node follows the delete-versus-edit rule.** A property write
older than the replacement's create loses to it wherever it arrives, since the create
wrote every property it carries; one newer than it — concurrent but later in Lamport
order — is applied to the new node, kept dormant first if it arrives between the delete
and the create, and lands wherever the new kind's vocabulary has that key. A rename a
collaborator makes while another retypes the node is therefore kept only if it is the
later write.

**Structure is not floored by the create.** The node's children keep their tree moves,
so a frame retyped to a group keeps its children on every replica, as a revived
container takes back its children. A child placed under a node that is now a leaf — a
collaborator's concurrent insert into a frame retyped to a rectangle — sits at the root,
as a child of a deleted node does, and returns to the node if a later write makes it a
container again. Every reconciliation reads a parent that cannot hold children
(``PenNode/Kind/canHaveChildren``) as it reads a tombstoned one.

**Nothing changes on the wire or in stored state.** The replacement is written in
operations every peer already understands, and the registers it touches are the ones a
delete and an undo already write; a relay forwards it as it forwards any other change.
A consumer that watches ``DocumentMutation``s sees a retype arrive as the node's removal
followed by its creation in the same batch.

> Considered and set aside (2026-10-29, issue z3B2wU): a generation number carried by
> every operation that names a node, so a write would apply only to the generation it
> was made against, causally rather than by Lamport order. It changes the operation
> format the relay and Penumbra decode, and it departs from the delete-versus-edit rule
> the ruling above names.

### Operation Log and Sync Protocol

The ``OperationLog`` is an append-only log of ``CRDTOperation`` values. Each
operation carries a ``Timestamp`` (unique ID), a ``VectorClock`` (causal
dependencies), and a ``CRDTOperation/Payload`` (the mutation).

The consuming app owns persistence and transport. The sync API is intentionally
minimal:

- **Local path:** Call ``EditableDocument/applyLocal(_:)`` with an ``EditOperation``.
  This updates the flat store, generates ``CRDTOperation``s, and returns them for
  the app to send to peers. It fails closed: the operation is checked against the
  same guards ``EditableDocument/apply(_:)`` enforces *before* `processLocal` sees
  it, because `CRDTDocument` mutates eagerly — an operation it has processed is
  already in the log and on its way to the peers. A refused edit throws the same
  ``EditingError`` it would outside collaborative mode, and leaves the log,
  the tombstones and the flat store exactly as they were.
  Two operations have no CRDT primitive of their own and are decomposed before
  replication: ``EditOperation/detachRef(_:)``, which is planned once — its ids are
  derived (``SubtreeIDPlan/detaching(_:refID:replica:avoiding:)``), namespaced by this
  peer's id so a concurrent detach of the same instance elsewhere creates distinct nodes,
  and avoiding the replica's tombstones as well as its live ids — and split into a delete
  and an insert, and
  ``EditOperation/replaceSubtree(_:)``, which becomes the deletes, property writes and
  inserts that add up to it. Both are validated as a whole first, so the decomposition
  cannot be refused half way through.
  ``EditOperation/setDocumentProperties(_:)`` — the root's `fonts`, `version`,
  `fileToken`, table declarations and root extras — replicates one
  ``CRDTOperation/SetDocumentProperty`` per key it changes, each its own last-writer-wins
  register (``CRDTDocument/documentPropertyTimestamps``), so two peers writing different
  root extras both keep theirs.
- **Remote path:** Call `applyRemote(_:)` on ``EditableDocument`` — or submit
  ``SessionOrigin/remote(_:from:)`` to a ``DocumentSession`` — with operations received
  from a peer, in any order. They are delivered causally (below), fed through the CRDT
  layer, and the resulting ``DocumentMutation``s applied to the flat store.
- **Catch-up:** Call `pendingOperations(since:)` on ``EditableDocument`` with a peer's
  vector clock to get the operations they haven't seen.

### Causal Delivery

A relay delivers late, out of order and more than once: a retry, a replay after a
reconnect, a joiner's snapshot that already holds some of what follows. The merges above
are order-free only for operations whose causal past has been applied — a write to a node
not yet created would be dropped, and an insert after a list position not yet known would
land at the end of the list, on one replica and not another; an insert applied twice
would appear twice. So Woodcase delivers causally and exactly once, in the replica
(``CRDTDocument``), for both ``EditableDocument``'s `applyRemote(_:)` and a
``DocumentSession``:

- An operation the clock already ``VectorClock/covers(_:)`` — applied before — or one
  already held is ignored.
- An operation whose ``CRDTOperation/dependencies`` the clock does not
  ``VectorClock/dominates(_:)`` is held (``CRDTDocument/heldOperations``); the Lamport
  clock witnesses it at once, so no local operation made meanwhile takes its id.
- Every held operation whose causal past has arrived is then applied, smallest id first,
  until none is ready — so the batch that brings a missing operation applies everything
  it was holding up.

Because each peer's operations are applied in the order it made them, the clock entry
for a peer says exactly which of its operations are here. A replica's own operations
replayed from an earlier run (*Offline replay*, below) are held like anyone's, and a
local operation made while some are held depends on them, so peers keep the replica's
order. `CRDTCausalDeliveryTests` covers the rules, and `SessionShuffledDeliveryFuzzTests`
— the relay contract — runs two sessions editing over several rounds while a network
delivers a random part of what is in flight, shuffled and partly twice; they converge on
every seed.

``CRDTDocument/processRemote(operation:document:)`` remains the raw step: it applies one
operation as given, without waiting or deduplicating.

Held operations are not replica state: a snapshot does not carry them, and there is no
bound on how many a replica holds — a peer that sends operations whose causal past never
arrives grows the hold. The relay only stores and forwards operations it accepted from
an authenticated peer.

### Remote Input Is Untrusted

A peer can send any value a field's type allows — through a bug or on purpose — and a
relay replays what it stored to every peer that rejoins, so an operation that crashed one
replica would crash them all, again on every reconnect. Nothing a peer sends may trap or
hang a replica (the multiplayer relay's security review, H5; leaf Ol1s6D).

The clocks are the one place remote values meet arithmetic: witnessing a time sets the
Lamport clock to `max(local, remote) + 1`, which traps on `UInt64.max`, and a merged
vector clock entry for this replica is the base its next local operation increments. So
``CRDTDocument/validateRemote(_:)`` refuses an operation whose own time or any dependency
entry ``LamportClock/admits(_:after:)`` rejects: past ``LamportClock/ceiling``
(2⁵³ − 1, the multiplayer relay's `MaxTime` and the largest integer JSON carries exactly),
or more than ``LamportClock/maximumLead`` (2³²) ahead of the local clock. The relay's own
jump bound is far tighter (10⁶ past the room's high-water time); the replica's is loose
because it judges against its own clock, which may lag the room's while it catches up,
and it must never refuse an operation the relay accepted from an honest peer. It is a
backstop for running without a relay, not a second policy.

A refused operation is not logged, witnessed or applied: the document, the clocks and
the log stay exactly as they were. The refusal is a ``RemoteInputError`` the app reports —
on ``CommittedChange/rejected`` for a ``DocumentSession`` (the rest of the batch still
lands), or returned by `applyRemote(_:)` on a bare ``EditableDocument``. A snapshot is
checked the same way by ``CRDTSnapshot/validate()`` before a replica adopts it: its clock
and vector clock must be under the ceiling, and its tree must hold no parent cycle, which
the next move's cycle check would walk forever.

Everything else a peer sends is safe as given: an unknown id, list or position is a
no-op; a property path or value the codec does not accept leaves the property as it was
(see ``CRDTDocument``'s property codec); a create whose parent the tree refuses — the node
itself or its descendant — places the node at the root rather than closing a parent cycle
in the flat store. Nesting depth is bounded where an operation is decoded: Foundation's
`JSONDecoder` refuses a document nested deeper than 512 levels with an error.
`RemoteOperationFuzzTests` throws hostile operations — extreme times and dependency
entries, junk ids and paths, extreme and deeply nested values, self-parented creates — at
a replica and holds it to that.

### Snapshots and State Transfer

A ``CRDTSnapshot`` captures the complete CRDT state as a `Sendable` value type.
This enables the "Hot Swap" scenario: a peer joins a live session and initializes
from another peer's current state rather than replaying the entire operation history.

A replica is a document *and* the CRDT state that says how it came to be, and the two must
agree. So a joiner takes both from the donor, together, as a ``CRDTStateTransfer`` — the
donor's materialized document and its snapshot, taken at one moment. The joiner's own file
plays no part: it may be older than the session or another file entirely, and a store built
from it would disagree with the donor's CRDT state on every node either changed.

A ``CRDTStateTransfer`` and a ``CRDTOperation`` are the *only* things that travel between
peers. A ``CRDTDocument``, like the ``EditableDocument`` it shadows, is not `Sendable`:
each peer's document stays in the isolation domain that owns it, and convergence happens by
exchanging values. See *Who owns a document* in <doc:EditingDocuments>.

```swift
// Donor: take its document and CRDT state together, and serialize them
let transfer = try #require(editable.stateTransfer())
let data = try JSONEncoder().encode(transfer)

// Joiner: join from the donor's document and state
let received = try JSONDecoder().decode(CRDTStateTransfer.self, from: data)
let joined = try EditableDocument(joining: received, peerID: myPeerID)

// Replay any offline operations the joiner had queued, before editing
joined.replayOfflineOperations(offlineOps)
```

An app editing through a ``DocumentSession`` joins with
``DocumentSession/init(joining:author:file:synced:merger:)`` instead, which wraps the
joined document in a fresh session (*Joining a live session* in <doc:Session>).

The transfer is validated first (``CRDTStateTransfer/validate()``): its snapshot as
``CRDTSnapshot/validate()`` checks one, and its document must hold no node the snapshot
deleted. The snapshot's log is adopted under the joiner's own peer id, and its Lamport
clock advanced, so the joiner's operations neither carry the donor's id nor collide with
its timestamps. The snapshot carries each node's existence register and the writes kept for
deleted nodes (<doc:CRDTArchitecture#Node-Existence>), so a joiner brings a node back exactly
as the donor would. Held operations do not travel: the donor's are still on their way to the
joiner from the relay.

**Offline replay.** A peer that edited while disconnected and rejoins from a donor —
keeping its peer id, which the relay binds — replays its offline operations as it would
take anyone's. Those the donor's state already covers are ignored; the rest are applied
in causal order; and one whose causal past the donor lacks (an operation from a third
peer the joiner saw and the donor has not yet) is held rather than applied against a list
position or node the joiner does not have. Applied, they are in the joiner's log, so
`pendingOperations(since:)` sends them on. Replay every offline operation in one call
before the first local edit: one replayed after a local edit would be taken for a
duplicate.

### Seed Fingerprint

Replicas converge only from a common seed. A ``CRDTDocument`` built from a document gives
that document's own nodes the genesis list positions (``PeerID/genesis``) and no
property timestamps, and starts its Lamport clock at the latest of those positions, so every replica seeded from the same document agrees on them without a
word exchanged — and two replicas seeded from *different* documents share ids that mean
different things. Their operations must not be mixed; a peer seeded from another file
joins from a donor's state instead.

``SeedFingerprint`` is how peers tell. ``CRDTDocument/seedFingerprint`` (and
``EditableDocument/seedFingerprint``, `nil` for a document that is not collaborative) is
a 32-byte digest of the document the replica was seeded from:

- **Equal seeds, equal fingerprints.** It depends on the document alone, never the peer
  id, so every replica seeded from an equal ``PenDocument`` reports the same one.
- **The seed's, not the current document's.** Edits do not change it.
- **Carried, not recomputed.** A ``CRDTSnapshot`` holds it, so a replica restored from one
  — or joined from a ``CRDTStateTransfer`` — reports its donor's: the session's seed, though
  its own document is the donor's edited one. A peer that joined by Hot Swap and later
  rejoins still matches the peers seeded from the original.

It is SHA-256 over the scheme prefix `woodcase.crdt-seed.v2` and a newline, then the seed's
canonical encoding: compact JSON with every object's keys sorted and slashes unescaped,
and non-finite numbers written as strings. The encoding is deterministic: sorting at
output removes dictionary iteration order (Swift seeds it afresh in each process), the
model stores no set, and `JSONEncoder` writes each number in the shortest form that reads
back as the same value. A replica seeded through ``CRDTDocument/init(peerID:document:)``
fingerprints ``EditableDocument/materialize()``, the document as the flat store holds it,
so equal input documents always meet. Two documents that are not `==` but encode alike —
`-0.0` and `0.0`, or an integer and the equal double — share a fingerprint; they also
seed identical replicas. `CRDTSeedFingerprintTests` pins the encoding and a digest.

The fingerprint is a plain digest. An app that sends it somewhere it should not be
readable keys it first.

### Checkpoints and Log Truncation

Over time the operation log grows unbounded. Checkpoints provide a coordination
mechanism for truncation: each peer broadcasts its ``VectorClock`` via
``EditableDocument/checkpoint()``, the app computes the consensus clock using
``VectorClock/minimum(of:)``, and all peers truncate acknowledged operations
with ``EditableDocument/truncateLog(acknowledgedBy:)``.

Woodcase provides the clock and truncation primitives. The consuming app owns
peer discovery, checkpoint exchange, and consensus computation.

> Important: Truncation reclaims the **operation log only**. The convergence
> metadata — ``TreeMoveCRDT``'s move log, RGA tombstones, and the LWW property
> maps — is never pruned by anything; it grows for the life of the document.
> Consensus also requires a complete peer set for ``VectorClock/minimum(of:)``,
> so a deployment with open-ended peer identities never reaches a consensus
> clock and never truncates. (Recorded during the 2026-08-31 CRDT-routing
> spike; see the note on job leaf `aPPZS`.)

### DocumentMutation

``DocumentMutation`` is the bridge between the CRDT layer and the flat store.
After processing a remote operation, ``CRDTDocument`` returns mutations like
`.setChildren`, `.setProperty`, `.createNode`, and `.deleteNode` that the
``EditableDocument`` applies to update its observable state.

A batch of remote operations ends with a reconciliation, because the list CRDTs may
hold an order the tree move CRDT disagrees with. The whole-document pass,
``EditableDocument/reconcileChildrenWithParents()``, is its definition; a batch runs
``EditableDocument/reconcileChildrenWithParents(after:)`` instead, which settles only
the nodes and lists the batch's `FlatStoreJournal` names — every write a mutation made,
noted before it landed — and agrees with the whole pass on every key while the flat
store agreed with the CRDT before the batch. It does after every local edit too, which
settles its own journal the same way. `RemoteReconcileFuzzTests` holds the two to
each other after every batch of random concurrent edits.

## Pages

A page is a node of the replicated tree and lists only. The list
``CRDTDocument/rootListID`` orders page ids, a page's own list orders its boards, and a
board's tree parent is its page, so one timestamp order settles every race between
reparenting and changing page. Three payloads are the pages' own:
``CRDTOperation/CreatePage`` (the header; each board follows as a create under it),
``CRDTOperation/DeletePage`` and ``CRDTOperation/SetPageProperty``. Page order and board
moves use the list and tree payloads.

Two registers sit beside the existence register nodes and pages share. The kind register
(``CRDTDocument/kinds``), written by every create, says whether an id is a page or a node:
the newest create decides, and a node property write to a page's id is kept dormant.
Page records (``CRDTDocument/pageRecords``) keep every header value ever written, live
page or not, by plain last-writer-wins. Both are required fields of a ``CRDTSnapshot``.

Three invariants are settled from replica state after every batch and local edit: at
least one page shows, every node is under a page that shows, and an id is never both.

| Concurrent edits | Resolution |
|---|---|
| Delete page P, insert or move a board into P | The delete stands; the board settles on the first page, and undoing the delete returns it. |
| Delete page P, move a board out of P, or edit a board of P | The board is deleted; an edit is kept dormant for a create older than it. |
| Delete a frame, insert into it | The node goes to the nearest page that shows up its parent chain, else the first. |
| Deletes leaving no page | The page whose delete is newest is the **kept page**: shown, with its record's header. It drops once another page is live, and its boards settle on the first. Its deleter's undo is accepted over it. |
| Two renames, two reorders, one board to two pages | Last writer, first list entry and tree move order decide, as for nodes. |
| Delete a component's page, insert an instance elsewhere | The instance dangles and lint names it. |

A page delete and a subtree replace are judged once, over everything they remove, and
then sent as primitives that are not judged again.

Any page id a file may hold is taken, a slash included, but one: ``CRDTDocument/rootListID``
names the page list itself. The boundary refuses it, as a page's id or a created node's
(``RemoteInputError/invalidPageID(_:)``), and extras holding a page's own keys
(``RemoteInputError/reservedPageExtras(pageID:key:)``). A local edit is held to the same,
so a replica sends nothing its peers refuse: it throws
``EditingError/invalidNodeID(id:)`` or ``EditingError/reservedPageExtras(pageID:key:)``,
and a document already holding the reserved id cannot be shared
(``EditableDocument/makeCollaborative(peerID:)``). Anything that depends on the state a
peer's operation finds is logged and settled.

``CRDTStateTransfer/validate()`` walks every page, refusing an id held twice, pages or
page headers other than the ones the snapshot shows, and a page record holding what no
operation may write. Each is read from replica state alone, so no honest donor is refused
for the order its operations arrived in.

A file merge that adds a page to a session showing the kept page re-creates the kept page
for good first (<doc:Session>, *Pages and saving*).

## Topics

### Clock Primitives

- ``LamportClock``
- ``Timestamp``
- ``VectorClock``
- ``PeerID``

### Conflict Resolution

- ``LWWRegister``
- ``LWWPropertyMap``
- ``CRDTDocument/DormantWrite``
- ``RGAList``
- ``PositionID``
- ``TreeMoveCRDT``

### Replication

- ``CRDTDocument``
- ``CRDTOperation``
- ``OperationLog``
- ``DocumentMutation``
- ``PropertyDiff``
- ``RemoteInputError``

### State Transfer

- ``CRDTSnapshot``
- ``CRDTStateTransfer``
- ``SeedFingerprint``
