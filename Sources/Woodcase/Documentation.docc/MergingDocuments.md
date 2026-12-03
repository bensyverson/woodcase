# Merging Documents

Fold an external version of a document into the local one, key by key, as ordinary
edit operations.

## Overview

When an agent rewrites a .pen file that an editor also has open, the editor holds three
versions of one document: the **base** both sides started from (what it last read or
wrote), **ours** (the local document, possibly with unsaved edits), and **theirs** (the
file as it now stands on disk). ``DocumentMerge/merge(base:ours:theirs:)`` takes every
change theirs made and keeps every change ours made. Where both changed the same thing
differently, **the local change wins** and a ``MergeConflict`` says so.

```swift
let result = DocumentMerge.merge(base: lastWritten, ours: local, theirs: onDisk)
for conflict in result.conflicts {
    print(conflict.subject, conflict.kind, conflict.base, conflict.ours, conflict.theirs)
}
```

The ``MergeResult`` holds ``EditOperation``s to apply to ours in order, so a merge is
undoable and attributable like any other edit. An editor applies them through its
``DocumentSession``, never through ``EditableDocument/apply(_:)`` directly.
``DocumentMerge/diff(from:to:)`` is the same merge with no local changes: the operations
that turn one document into another.

A merge is pure and synchronous, and none of the three documents changes. It is built
from two change sets, base→ours and base→theirs (see ``DocumentChanges``), and is pruned
by revision tokens: a subtree whose ``EditableDocument/revision(of:)`` matches on both
sides is never walked. So merging a small edit into a large document costs little.

Every conflict is a *report*, not a question. The merge resolves each one itself, and
the conflict carries base's, ours' and theirs' values, in the file's own JSON shape, so
a consumer can say what happened ("ben overrode claude's fill") and offer to take the
other side. `nil` means a side does not hold the subject; ``AnyCodable/null`` means it
holds it unset.

## The rules

Every rule is the same rule applied to one key: **a key only theirs changed takes
theirs' value; a key only ours changed, or both changed alike, keeps ours'; a key both
changed differently keeps ours' and is reported.** Each row below is that rule applied to
one kind of key, or an exception the structure forces.

### Keys

| Subject | What counts as one key | When both changed it differently |
| --- | --- | --- |
| A node property | One ``NodePropertyCodec`` path (`common.name`, `kind.width`) | ``MergeConflict/Subject/property(nodeID:path:)``, ``MergeConflict/Kind/bothChanged`` |
| A metadata entry | One top-level key of `common.metadata`, or one key under `metadata.woodcase` (<doc:PenMetadataNamespace>) | ``MergeConflict/Subject/property(nodeID:path:)``, at the entry's path: `common.metadata.woodcase.state` |
| A node extra | One `extras.<key>`: a key the file wrote that the node's type does not model | ``MergeConflict/Subject/property(nodeID:path:)`` |
| A node's type | `kind.type`, standing for *every* `kind.*` key | ``MergeConflict/Subject/nodeType(nodeID:)``; see below |
| A descendant override | One key of one descendant's entry in a `ref`'s `descendants` | ``MergeConflict/Subject/descendantOverride(nodeID:descendant:key:)`` |
| A whole-node descendant replacement | The whole entry, when any side writes one | The same subject, with a `nil` key |
| A root override | One key of a `ref`'s root overrides | ``MergeConflict/Subject/rootOverride(nodeID:key:)`` |
| A node's parent | Which node it sits under | ``MergeConflict/Subject/parent(nodeID:)`` |
| A variable, import or theme axis | One name, alias or axis | ``MergeConflict/Subject/variable(_:)``, ``MergeConflict/Subject/importAlias(_:)``, ``MergeConflict/Subject/themeAxis(_:)`` |
| A root property | `fonts` (whole), `version`, `fileToken`, each root `extras.<key>` | ``MergeConflict/Subject/document(key:)`` |
| A table's declaration | Whether `variables`, `imports` or `themes` is written, even as `{}` | ``MergeConflict/Subject/document(key:)``, keyed by the table's name |
| A container's declared `"children": []` | Whether an empty container writes the key | Cannot clash: a yes-or-no both sides changed, they changed alike |

A node **both sides added with one id** merges against an absent base: a key only one
side set is taken, and a key both set differently keeps ours' and is reported as
``MergeConflict/Kind/addedTwice``.

**Type.** A retype replaces the node's whole kind payload, so the type stands for every
`kind.*` key. If only theirs retyped the node and ours touched no `kind.*` key, the node
takes theirs' type and kind. If ours touched any `kind.*` key, the node keeps ours' type
and the clash is reported once, as ``MergeConflict/Subject/nodeType(nodeID:)``. A node
extra depends on the type — `content` is an extra on a frame and a property of a text
— so an extra of theirs that the kept type models is reported rather than written.

### Existence

| Base | Ours | Theirs | Result |
| --- | --- | --- | --- |
| ✓ | ✓ | deleted | Deleted — unless ours edited the node or anything under it, or added something under it (reordering its children alone does not count); then the node is kept, with every ancestor theirs deleted, each reported as ``MergeConflict/Kind/editedLocallyDeletedExternally``. |
| ✓ | deleted | ✓ | Stays deleted. If theirs edited it or anything under it, the topmost node ours deleted is reported as ``MergeConflict/Kind/deletedLocallyEditedExternally``, carrying base's and theirs' subtrees so it can be restored. |
| — | — | added | Inserted — unless its parent does not survive the merge (ours deleted it) or becomes a leaf (ours retyped it); then the topmost such insert is dropped and reported as ``MergeConflict/Kind/orphanedExternalInsert``, carrying its subtree. |
| — | added | — | Kept. |
| — | added | added | Kept, merged key by key as described above. |

*Edited* means a content key, a parent change, a change to whether the node declares its
children, or a reorder of the children it kept. A child joining a container is the
child's edit, and a child leaving is not the container's. Delete-and-recreate of one id
reads as an edit.

A node kept for a local edit keeps only the ancestors it still sits under in the merged
tree: when theirs moved the edited node out of a container theirs then deleted, that
container goes.

**Components.** A component theirs deleted while the merge still has an instance of it
(ours added or kept one) is kept with its whole definition, and any container theirs
deleted around it, reported as ``MergeConflict/Kind/componentKeptForLocalInstance``. A component theirs
moved to a later page is not kept: its instances resolve it there.

**Detaching.** A detach replaces a `ref` with a copy whose nodes have new ids, so a detach
in theirs reads as a delete of the instance plus an insert of the copy.

### Placement and order

- **Parent.** A move only theirs made is taken, except when theirs' new parent does not
  survive the merge (reported as ``MergeConflict/Kind/deletedLocallyEditedExternally``),
  when ours retyped that parent to a leaf, or when the move would put the node under
  itself once ours' moves are in (both reported as ``MergeConflict/Kind/bothChanged``).
  In each case the node stays under ours' parent, which is kept if theirs deleted it.
- **Children of a leaf.** A container theirs retyped to a leaf, which in the merge still
  holds children that ours gave it, keeps ours' type; the clash is reported as
  ``MergeConflict/Subject/nodeType(nodeID:)``.
- **Sibling order.** In each merged child list (and each page's boards), the members
  every side holds keep one relative order: theirs' when only theirs reordered them,
  otherwise ours'. When both reordered them it is reported as
  ``MergeConflict/Subject/childOrder(parentID:)``. Every other member goes right after
  its nearest preceding sibling on its own side; when both sides insert after one
  sibling, ours' insert stays next to it and theirs' follows.

### Component loops

Neither side can make components contain each other — an edit that would is refused —
but two sides can each add half of a loop: ours puts an instance of `Badge` in `Card`
while theirs puts one of `Card` in `Badge`. The merge resolves as above, replays its
operations on a copy of ours, and looks for a loop ours did not already hold. For each,
it traces an edge ours lacks to the external change that made it and leaves that change
out — the local side is kept — reporting it as ``MergeConflict/Kind/wouldCloseComponentLoop``:

- an external **insert** is dropped (``MergeConflict/Subject/existence(nodeID:)``, the
  subtree in ``MergeConflict/theirs``). A node the local side or base already held, which
  theirs moved into it, goes back where it was, or to its page's top level when that place
  is gone, as a ``MergeConflict/Subject/parent(nodeID:)``;
- an external **move** is left undone (``MergeConflict/Subject/parent(nodeID:)``);
- of an external **rewrite**, only the part that closes the loop is left out, and every
  other change theirs made to the node merges:
  - a `reusable` flag (``MergeConflict/Subject/property(nodeID:path:)``, `common.reusable`);
  - a retype into a `ref` (the same subject, `type`): the node keeps its type, and what
    theirs deleted from under it stays deleted;
  - a retargeted `ref` (`kind.ref`), together with the overrides and variant theirs
    wrote with it (`kind.descendants`, `kind.rootOverrides`, `kind.variant`), which name
    nodes and axes of the component they point at;
  - a single override key, or a whole replacement, naming the component
    (``MergeConflict/Subject/descendantOverride(nodeID:descendant:key:)``,
    ``MergeConflict/Subject/rootOverride(nodeID:key:)``).

Every other change of theirs is taken, and ``MergeResult/keepsLocalChanges`` is true. A
merge's operations may still pass through a loop *between* two of them — theirs swapped
which component holds which — though the result, checked whole, holds none. See
<doc:ComponentLoops>.

### Guards on authored writes

A merge takes what theirs' file holds, so a session applies its operations with the
guards on authored writes off: the component-loop rule, the refusal to write overrides on
a `ref` naming a variants set (``EditingError/variantSetUnsupported(refID:setID:)``) and
the refusal to make a note or a browser reusable
(``EditingError/reusableNotKept(nodeID:type:)``). Refusing them would leave the file
unfollowable without unmaking its state. A merge can also combine the two sides into such a
state, as when ours points a `ref` at a variants set and theirs writes its overrides; both
changes are kept.

### What a merge does not do

- **No heuristic id matching.** Nodes are matched by id and nothing else. A writer that
  mints new ids for nodes it did not mean to replace — or rewrites the whole file with
  fresh ids — reads as a delete of every old node and an insert of every new one. Local
  edits to the old nodes then surface as ``MergeConflict/Kind/editedLocallyDeletedExternally``.
  Guessing which new node "is" which old one would make the merge unpredictable, so the
  merge leaves that to the writer: keep ids stable.
- **Equal revisions are trusted.** The walk prunes any subtree whose 64-bit revision
  token is equal on both sides. Two different subtrees that hash alike would read as
  unchanged and be skipped. The chance is about one in 2⁶⁴ per comparison, and the merge
  accepts that risk rather than re-comparing pruned subtrees.

## Pages

Pages are matched by id, and boards are matched by id across all of them, so a board theirs moved to another page is one board with a new place: an edit ours made to it applies to that one board. A node's place is its parent or, for a top-level node, its page, and its index there. In a conflict, ``MergeConflict/Subject/parent(nodeID:)`` carries the page's id for a top-level node, and ``MergeConflict/Subject/childOrder(parentID:)`` takes a page's id for a page's boards.

- **Header.** A page's name and each of its extras merge apart, local changes winning (``MergeConflict/Subject/pageName(pageID:)``, ``MergeConflict/Subject/pageExtra(pageID:key:)``).
- **Order.** Pages order by the sibling rule, reported as ``MergeConflict/Subject/pageOrder``.
- **Deleted by theirs.** The page goes, unless ours changed its header or a node the merge keeps is on it: one ours edited, added or moved there, or a component kept for a local instance. Then the page stays, with what must stay on it (``MergeConflict/Subject/pageExistence(pageID:)``).
- **Deleted by ours.** The page stays deleted. When theirs edited or added to it, the conflict carries theirs' page. A board theirs moved onto it stays where ours has it, and is never deleted for that.
- **The last page.** When the two sides delete every page between them, theirs' last deletion is not taken (``MergeConflict/Kind/lastPageKept``).
- **One id, two kinds.** A page one side adds under an id the merge holds as a node, or the reverse, is left out as ``MergeConflict/Kind/addedTwice``; the local side is kept.

A component ours deleted that theirs newly instances stays deleted: the instance is taken, dangling, and the conflict carries the component.

A ``DocumentSession`` follows a file of several pages with an ordinary merge, so the change is invalidated, broadcast and kept out of the undo history like any other. A shared session is the exception, until collaborators can receive pages: when its file changed and any side holds several pages, or the merge would change a page, it applies nothing, keeps its merge base and reports ``MergeConflict/Kind/pagesNotMerged``, so no save writes over the file. A file that holds exactly the session's document leaves it in sync.

## The operations

The operations are ordered so each one applies when its turn comes:

1. Imports, theme axes and variables added or changed, then the root's properties. Then
   changed page headers, and new pages, empty.
2. Nodes that become containers are retyped.
3. Every page's boards, then every changed child list, is built, parents first: new
   subtrees are inserted whole, and existing nodes are moved to absolute indices. Only
   the nodes whose order changed are moved, since a move writes a node's place: a node
   that only slides up or down as its siblings come and go is left alone, and a node
   leaving a list stays in it until it is moved or deleted. Because a container's own place
   is final before its list is built, no move puts a node under itself; a parent and
   child that swap nesting are two plain moves.
4. Each kept node's content, as one ``EditOperation/setProperties(_:)`` per node. This
   comes after the structure, so a ref retargeted to a new component finds it.
5. Nodes that become leaves and by now hold no children are retyped. This includes an
   instance that stops being one, which must let go of its component before that
   component's delete. Then come the deletes, topmost nodes only, with subtrees holding
   no component first.
6. The remaining nodes that become leaves are retyped once their children have gone. A
   container left empty then gets or loses its declared `"children": []`, through
   ``EditOperation/UpdateKind/emptyChildren``, which a collaborative session replicates
   like any other declaration (<doc:CRDTArchitecture#Declared-Child-Lists>).
7. The removed pages, empty by now, are deleted, and the pages moved into order.
8. Variables, imports and theme axes removed, then each table's declaration.

An id can pass from a page to a node or back, and a delete frees it first. A page whose id a new node takes is emptied onto a holding page and deleted before the structure is built. A new page whose id a doomed node still holds is built on a holding page of its own, and inserted once the node is deleted. Holding pages are deleted with the removed ones.

``MergeResult/keepsLocalChanges`` says whether the merged document still differs from
theirs, meaning local work survived. A session that adopted the file then stays dirty.
Merging the same external version a second time yields no operations.

## How it is tested

The table tests under `Tests/WoodcaseTests/Merge/` pin each rule. `DocumentMergeFuzzTests`
has both sides draw 50 random edits each from `RandomEditGenerator`'s merge set: retypes
both ways, declared-empty child lists and tables, node and root extras, reparenting to
explicit indices, component deletes that detach their instances, overrides and detaches.
It then checks that:

- every operation applies without a refusal;
- the result satisfies a per-key oracle that restates the rules above independently of
  the resolver;
- a second merge emits nothing;
- `PageMergeFuzzTests` does the same on a three-page document, with page operations and
  boards moved between pages;
- when ours equals base, the merge reproduces theirs exactly, and when theirs equals
  base, it emits nothing;
- edits confined to disjoint subtrees merge to the same document as replaying theirs'
  operations onto ours.

Twelve seeds run in the everyday suite. For a wider sweep, set a seed count and filter
to the suite:

```sh
WOODCASE_FUZZ_SEEDS=1000 swift test --filter DocumentMergeFuzzTests
```

## Topics

### Merging

- ``DocumentMerge``
- ``MergeResult``
- ``MergeConflict``

### Comparing

- ``DocumentChanges``
- ``NodeChange``
- ``NodeChangeKey``
- ``DocumentChangeKey``
