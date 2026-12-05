# The Woodcase Metadata Namespace

Everything Woodcase keeps in a node's `metadata` lives under one key, `woodcase`; the
spellings from before it are still read, and both merges resolve it key by key.

## Overview

Pen keeps every `metadata` key on every node it draws, nested values included (on notes,
prompts, contexts (both since removed from the format) and text, probed with the headless engine 0.3.11, format 2.21 —
`project/2026-10-11-what-pen-keeps-on-a-note.md`). It does **not** keep the `metadata`
of a `ref` node, nor `metadata` inside a `descendants` override (pen CLI 0.3.11,
2026-10-20, leaf 9Sw8C0): see *Natural paths* below. Woodcase stores what it owns there
under one object, so the keys say whose they are and cannot collide with anyone else's
metadata:

```json
{ "type": "note", "name": "Device check", "content": "Does the scanner …",
  "metadata": { "woodcase": { "type": "postit", "author": "claude",
                              "stage": "Capture", "fontSize": 15 } } }
```

```json
{ "type": "frame", "name": "Button", "reusable": true,
  "metadata": { "type": "component",
                "woodcase": { "role": "button", "props": { "label": "Label" } } } }
```

`metadata.type` stays the schema's own key, beside the namespace. The decision is Ben's
(Penumbra `project/2026-10-11-notes-comments-and-spans.md`, decisions 1–3).

**Metadata always has a type.** Pen's schema requires one
(`metadata?: { type: string; [key: string]: any }`), so Woodcase never writes metadata
without (Ben's ruling, 2026-10-11): metadata a write creates, or leaves without a type,
takes ``PenMetadata/woodcaseType`` (`"woodcase"`); an old post-it's `type: "postit"` is
rewritten to it when the type moves into the namespace; and metadata holding nothing but
`type: "woodcase"` is removed, since that type only exists to make other keys valid. A
type anyone else wrote is never touched. The rule applies wherever Woodcase *authors*
metadata — a `set` (deep key or whole object), `add`, `replace`, `woodcase migrate`, the
three-way merge's merged value — and to ``PenMetadata/subscript(woodcase:)``. A raw
``EditOperation`` (an undo, an editor's `updateCommon`) and a CRDT entry write land
exactly as written: a peer must reach what the writing peer's own store holds. Since every
authored write carries its type as its own entry, the CRDT can only end typeless when one
peer clears a node's metadata while another adds to it; the next authored write to that
node types it again.

### The keys

``PenMetadata/WoodcaseKey`` lists every key, in its groups
(``PenMetadata/WoodcaseKey/Group``):

| Group | Keys | Read by |
|---|---|---|
| code generation | `props`, `role`, `states`, `action`, `scroll` | ``ComponentAnalyzer``, ``PageAnalyzer``, ``EditableDocument/parameters(ofComponent:)``, the `codegen-*` and `clipped` lints |
| notes | `type`, `state`, `author`, `leaf`, `stage`, `copiedFrom`, `anchor`, `replyTo`, `createdAt` | ``PenPostIt/Metadata``; see <doc:PenPostItConvention> |
| a note's text style | `fontFamily`, `fontSize`, `fontWeight`, `fontStyle`, `letterSpacing`, `lineHeight`, `textAlign`, `textAlignVertical`, `scale` | the note's look; Pen strips a note's own text style on load, so it lives here. `scale` is the size of the look itself — radius, padding, shadows, author line, a card's chrome — as a factor, independent of the type size (``PenNode/noteScale``; <doc:PenPostItLook>, *Scale*) |
| a text's protected decoration | `textDecoration` | ``PenTextDecoration`` and ``PenNode/protectingTextDecoration()``: ``PenParser`` keeps a text's native `underline` and `strikethrough` and this key in step on every read and write, so Pen — which strips the native keys — cannot lose them; see <doc:PenRichText>, *Underline and strikethrough survive Pen* |
| a text's rich text | `spans` | ``PenMetadata/textSpans`` and ``PenNode/appliedRuns``: the layout, the renderer and the `spans-stale` lint; see <doc:PenRichText> |
| a stroke's dash | `strokeDash` (a file writes the lengths in format 2.26's own `strokeDash`; see *A dash is written natively*) | ``PenNode/strokeDash`` (``PenStrokeDash``): every renderer and emitter, the planner and the `stroke-dash-ignored` lint; an inspector reads it as a field through ``PenSchema/woodcaseFields(for:)``; see <doc:PenRendering>, *Dashed strokes* |
| editor state | `locked`, `defaultTextStyle` | an editor: a locked node (``PenNode/isLocked``: the key is the boolean `true`) is not selected or hit on the canvas, only in its layer list (Penumbra spec §14, the integrator's ruling of 2026-10-15), and the edit planner refuses every write to it and everything inside it but its ``LockExemptProperty`` values — the lock, this mark, visibility and the name (<doc:EditPlanning>, *Locked nodes*; Ben's ruling of 2026-10-28); an inspector reads it as a field through ``PenSchema/woodcaseFields(for:)``. The format has no lock, and Pen keeps the key and ignores it. `defaultTextStyle: true` marks a text as the document's default text style, since the format has no document-level metadata (Penumbra spec §6.3, Ben's ruling of 2026-10-18): ``EditableDocument/defaultTextStyleNodeID()`` finds the first marked text in document order and ``EditPlanner/planMarkDefaultTextStyle(nodeID:in:)`` moves the mark; only a text's mark counts, and only a text takes it as a field. A write of either is held to `true` or `false` on any node, as every key's form is held whatever the node |
| a stroke's miter limit | `strokeMiterLimit` | ``PenNode/strokeMiterLimit``: every renderer and emitter, painted extent and the stroke-band hit test; Pen's 4 where absent; see <doc:PenInteroperability>, *Miter Limits and Shadow Spreads Live in Metadata* |
| a shadow's spread | `shadowSpread` | ``PenShadowSpread`` and ``PenNode/shadowSpread(forEffect:)``: the CG renderer and SVG export, and the `shadow-spread-stale` lint; one entry per spread shadow, addressed by its place among the effects and stale once that shadow changes |
| a node's blend mode | `blendMode` | ``PenNode/blendMode``: every renderer and emitter (the CG renderer, SVG export, React and SwiftUI), as one isolated group. A write never emits a top-level `blendMode`. Pen keeps the key (pen CLI, 2026-10-20) |
| a connection's routing and arrowheads | `routing`, `startArrowhead`, `endArrowhead` | ``PenNode/connectionStyle`` (``PenNode/ConnectionData/Style``): the CG renderer, ``PenNode/ConnectionData/Drawing`` (the geometry RapidPro draws too), the connection hit test and painted extent, and the `connection-style-ignored` lint. Penumbra ruling R11: a format extension beyond Pen. A file stores the connection as a `path` Pen keeps, with these keys beside `connector`, so they survive a save through Pen; absent is straight with no arrowheads, and an editor writes ``PenNode/ConnectionData/Style/newConnector`` on a connector it creates. See <doc:PenRendering>, *Connections* |
| a connection's ends, in a file | `connector` | only the codec: a file stores each connection as a `path` with `{source, target}` here (``PenNode/ConnectionData/Ends``), and a parse turns that path back into the connection, so a node Woodcase holds carries only what the key held beside the ends: an unknown key stays in the connection's metadata, and `extras` holds the connection's own keys the route owns (`width`, `height`, `geometry`, `viewBox`), read back onto the node. See <doc:PenEngine>, *A file stores a connection as a path* |

Every key of the last six groups but `textDecoration` is read and written at a natural
path — `kind.strokeDash`, `common.locked`, `kind.spans`, `kind.routing`, and a shadow's spread as a `spread`
field on the shadow in `kind.effects` — not at its storage path; see *Natural paths* below.

### Natural paths

**A key that stands in for a property Pen's format lacks is read and written at a natural
path, and Woodcase decides where it is stored** (Ben's ruling, 2026-10-20;
`project/2026-10-20-natural-paths-for-woodcase-properties.md`). One table,
``PenMetadata/WoodcaseKey/naturalPath`` with ``PenMetadata/WoodcaseKey/naturalPathTypes``,
names each:

| Natural path | Stored at | Node types |
|---|---|---|
| `kind.blendMode` | `metadata.woodcase.blendMode` | the drawn shapes, text, icons, frames and groups (``PenNode/blendedTypes``) |
| `kind.strokeDash` | `metadata.woodcase.strokeDash` | frame, rectangle, ellipse, polygon, path, line |
| `kind.strokeMiterLimit` | `metadata.woodcase.strokeMiterLimit` | as above, but not line |
| `common.locked` | `metadata.woodcase.locked` | every type (``NodePropertyCodec/naturalCommonPaths``) |
| `kind.defaultTextStyle`, `kind.spans` | `metadata.woodcase.defaultTextStyle`, `.spans` | text |
| `kind.routing`, `kind.startArrowhead`, `kind.endArrowhead` | `metadata.woodcase.routing`, `.startArrowhead`, `.endArrowhead` | connection |
| `codegen.props`, `codegen.role`, `codegen.states`, `codegen.action`, `codegen.scroll` | `metadata.woodcase.props`, `.role`, `.states`, `.action`, `.scroll` | every type (``NodePropertyCodec/naturalCodegenPaths``) |
| `note.type`, `note.state`, … `note.createdAt`, and `note.fontFamily` … `note.textAlignVertical` — aliases | `metadata.woodcase.type`, `.state`, …, the same keys, whose raw paths stay accepted | note (``NodePropertyCodec/naturalNotePaths``) |
| `spread` on a shadow in `kind.effects` | `metadata.woodcase.shadowSpread`, one entry per spread shadow, by its place among the effects | every type that takes effects |

The codec converts at the door (``NodePropertyCodec/storingNaturalPaths(_:on:)``): a
write of `kind.strokeDash` is planned, applied, replicated and undone as the ordinary
metadata write it stands for, and a read of it reads the stored key. `woodcase set`,
batches, `tree --props`, `find`, `woodcase schema` (the rows name the stored key under
`.pen key`, which for a dash is `strokeDash`), ``PenSchema/field(_:for:)`` and the `doc` API all speak the natural path;
`get` prints the values a node sets under a `woodcase-owned` block, and in `--json` as
``NodeReport/properties``, beside the node JSON that keeps them in metadata. The typed
accessors — ``PenNode/strokeDash``, ``PenNode/strokeMiterLimit``, ``PenNode/isLocked``,
``PenNode/blendMode`` — are unchanged, and every renderer reads through them.

**The storage path is refused as a way in.** An authored write — a `set`, a batch, the
`doc` API, an inspector's planned intent, an override — that names
`common.metadata.woodcase.strokeDash`, or a deep key below it, is refused with
``EditingError/storedAtNaturalPath(nodeID:path:naturalPath:)``
("common.metadata.woodcase.strokeDash is stored for you; write kind.strokeDash"), so two
spellings of one write cannot drift. The whole `common.metadata` object is still written
as given, and reading `common.metadata` (or a deep key into it) still shows what is
stored. A raw ``EditOperation`` — an undo, a CRDT entry, a session edit — is not an
authored write and lands as written.

**The note keys and a note's text style take `note.*` aliases, and their raw keys stay
accepted** (leaf DPY8DH; rule 4, widened). The note convention is published for tools
without Woodcase (<doc:PenPostItConvention>), so `common.metadata.woodcase.state` is not
refused: it and `note.state` write the same key
(``PenMetadata/WoodcaseKey/storagePathRule`` is ``PenMetadata/WoodcaseKey/StoragePathRule/accepted``).
`get`, `tree --props`, `woodcase schema` (the note types' tables and `schema postit`) and
refusals print `note.*`. Only a note takes the aliases.

**The code-generation keys have a namespace of their own, `codegen.*`** (leaf tRzkPS; the
ruling's rule 4, widened the same day). Only Woodcase reads them, so the storage path is
refused as for the rest, and the namespace keeps them clear of any field Pen might add. A
deep key below one writes one entry of the object it holds, as it did at the storage path:
`codegen.props.label=Body/Title` declares one parameter, `codegen.states.hover=Btn02` one
variant, and `=null` drops one (``NodePropertyCodec/naturalStoragePath(of:)``); a deep key
below a storage path is refused naming the deep `codegen.*` path. ``ComponentAnalyzer``,
``PageAnalyzer`` and the codegen lints read the stored keys through
``PenMetadata/subscript(woodcase:)`` as before. An instance override of one —
`override Home/Save codegen.action=cancel` — is stored in the override's metadata (rule 6).

**A shadow's spread is a field of its shadow** (leaf oNeklc). Paths don't address array
elements, so the spelling is the one CSS, Figma and Sketch use:
`kind.effects=[{"type":"shadow","blur":8,"spread":4}]`. ``NodePropertyCodec/presentedValue(at:of:)``
reads `kind.effects` with each shadow carrying the spread it is drawn with — a stale entry
is not shown — and `get`, `tree --props` and the `doc` API read it that way; `get` lists
`kind.effects` among the Woodcase-owned values when a node draws a spread.
``NodePropertyCodec/value(at:of:)`` stays the stored effects, which undo, merges and
replication write back as they are. A planned write of `kind.effects` is the whole list, so
it restates every spread (``NodePropertyCodec/restatingShadowSpreads(_:on:)``): the shadows
naming one are stored by their new places, and every other entry — a moved shadow's old
place, a removed shadow's, a stale one — is dropped. A spread of `0` or `null` stores
nothing; one that is not a number is refused. Below the planner (a raw operation, the
codec's own ``NodePropertyCodec/setting(_:at:on:)``) a write whose shadows name a spread is
folded the same way, and one that names none is the plain effects write it always was. The
storage path is refused like the others, naming `kind.effects`; the schema lists `spread`
as a field of the shadow (``PenEffect/spreadField``), and ``PenSchema/woodcaseFields(for:)``
has no row for it.

**An instance override of a Woodcase-owned key is stored in the override's own
`metadata.woodcase`** (rule 6; Ben's ruling, 2026-10-20). `override Inst/Box
kind.strokeDash=[4,2]` — or `strokeDash=[4,2]` — writes
`descendants.Box.metadata.woodcase.strokeDash`, laid over what the entry already keeps
there (``NodePropertyCodec/foldingNaturalOverrideKeys(_:unset:onto:)``, the one fold the
planner, ``EditOperation/normalized(in:)``, the document's apply, the CRDT and decoding all
use). On expansion the override's metadata is laid over the component node's **per
entry**, `woodcase` key by key (``PenMetadata/overlaying(_:onto:)``): the component's notes
and other Woodcase keys still reach the instance, later edits to them still flow through,
and a `null` clears one key on that instance alone. The keys an override's metadata
holds are held to the shapes a `set`'s are (``NodePropertyCodec/checkAuthoredOverrideMetadata(_:on:nodeID:)``),
a text's spans among them, so a malformed value inside an instance is refused as it is on
a node of its own. An override of `kind.effects` names only
what it changes: one whose shadows name no spread leaves the spreads to the component (an
entry still applies where its shadow still matches), and one that names a spread stores the
override's own `shadowSpread` — an empty list when every spread named is `0`, which clears
the component's spreads on that instance; the same fold does it. An inspection (``EditableDocument/inspect(_:)``) lists an override
of `kind.effects` with each shadow carrying the spread the instance draws it with, so an
inspector that edits the list and writes it back restates every spread. The instance root takes the `ref`
node's own `metadata.woodcase` laid over the component root's
(``PenMetadata/instanceRoot(of:under:)``), so an override of the root, and an instance's
lock (`set Inst common.locked=true`), are written on the ref node. A raw
``EditOperation/OverrideRoot`` naming such a key writes, and its `unset` removes, that ref
metadata entry; its undo restores the entry as it stood, and a collaborator receives it as
the entry's own write (<doc:CRDTArchitecture>). A raw key a file from
before the rule wrote (`descendants.Box.blendMode`, or a ref's root override `blendMode`) is
read into that metadata on load. A file or an `add` that writes a natural field top-level on
a node is read into the node's own metadata the same way.

### A dash is written natively

Format 2.26 has `strokeDash` of its own, which Pen keeps and draws on nodes, on a `ref` and
in its overrides, so **every write of a file puts every dash in it there** (Ben's ruling,
2026-12-02: "we should always write dashes in Pen's native dash type from now on, but be
lenient on reading them in. But the next write should upgrade them"). In memory Woodcase
holds a dash in `metadata.woodcase.strokeDash`, wherever it is: parsing reads the native key
into it, and ``PenParser``'s encoders move it back out
(``PenDocument/spellingStrokeDashes()``), on each node of a type that dashes, on a `ref`'s
root, in each `descendants` override and in the nodes a `ref` writes into one or into its
slot. So a dash is read, merged, undone and replicated as every Woodcase-owned key is, and a
file that still keeps one in metadata is read the same and upgraded by the next write of
anything in it.

An operation that writes a dash another way — an `updateKind` or a patch of
`kind.rootOverrides` naming `strokeDash` — is held the same way. A replica sends the node
as it stores it, and the operation's inverse also writes back the metadata the dash moved
into, as its own step, so a later write of the dash by another author is kept.

- **The offset is retired** (leaf QeGWPo). Pen's schema has no dash offset, so Woodcase draws,
  writes and offers none. A file that still holds `metadata.woodcase.strokeDashOffset` keeps
  it untouched as an unknown key, `stroke-dash-ignored` names it as ignored, and a write of
  it is refused, by `kind.strokeDashOffset` or by its storage path
  (`common.metadata.woodcase.strokeDashOffset`, or the `woodcase` or `metadata` object holding
  it), in `set` and in `override`, on a node or inside an instance;
  `common.metadata.woodcase.strokeDashOffset=null` removes it.
- **A value the native key cannot hold**, anything but a list of numbers, stays in metadata,
  where `stroke-dash-ignored` names it. So does a dash on a type Woodcase does not dash, such
  as a text.
- **A null is never held**, since the file has no null dash. A `null`
  `metadata.woodcase.strokeDash` on a `ref` or in an override clears the component's dash on
  the instance, and is held and written as `[]`, solid; on a node of a type that dashes, the
  nodes a `ref` writes included, it is no key. Parsing and every edit do the same
  (``EditableDocument/apply(_:)``), so a document is held as its file reads back. A `null`
  `strokeDash` among a `ref`'s root overrides removes the instance's own, showing the
  component's.
- **A `ref`'s root overrides never hold a dash.** A raw write of `kind.rootOverrides` naming
  one, or another Woodcase-owned key, puts it on the ref's metadata, replacing the value there.
  ``EditOperation/normalized(in:)`` names `common.metadata` on such a write, so its undo
  restores both.
- **A variants set**'s nodes are read as any frame's are, so the same rule covers them.
- **Where one object writes both** `strokeDash` and a different `metadata.woodcase.strokeDash`,
  the native one is drawn, as Pen draws it, and the other is kept as
  `metadata.woodcase.shadowedStrokeDash`, which nothing reads, so that a write loses nothing.
- **Pen strips an override's metadata**, so a Woodcase override of a miter limit or blend is
  lost in a save through Pen; a dash, written natively, is not.

Content an instance wrote into its own slot keeps its values on the node itself, so a
planned `override` of it writes the node: a Woodcase-owned key is laid over the node's
other metadata, an unset or a `null` removes it, and a dash stays native where the node
writes it so.

**Pen drops these overrides**, and Ben accepts it: a `metadata` object in a `descendants`
override, and the metadata of a `ref` node, are both gone after Pen's load and save (pen CLI
0.3.11, 2026-10-20, leaf 9Sw8C0), as was the raw key before. Transfers run from Pen to
Penumbra, not round trips, and Pen ignores Woodcase's metadata anyway. The
`pen-drops-override` notice (<doc:WoodcaseLint>) names what a save through Pen would lose.

### One accessor

All Woodcase code reads and writes its keys through
``PenMetadata/subscript(woodcase:)``, never through ``PenMetadata/extensions``:

```swift
var metadata = node.common.metadata ?? PenMetadata(type: nil)
metadata[woodcase: .stage]                      // either spelling, the namespace winning
metadata[woodcase: .author] = .string("claude") // stored under woodcase; old spelling removed
metadata[woodcase: .leaf] = nil                  // both spellings removed
```

`spans` is the one key whose value is structured: its shape,
``PenMetadata/WoodcaseKey/Shape/textSpans``, holds an authored write to
``PenTextSpans/init(metadataValue:)``, and a refusal names what is wrong
(``EditingError/textSpansRejected(nodeID:reason:)``) — in an instance override too, where
the spans of a text inside an instance live (<doc:PenRichText>). Code reads it as typed spans through
``PenMetadata/textSpans``, which goes through the same subscript.

**Adding a key** is one case of ``PenMetadata/WoodcaseKey``, and, for a key that stands
in for a property the format lacks, its row in the natural-path table
(``PenMetadata/WoodcaseKey/naturalPath``, ``PenMetadata/WoodcaseKey/naturalPathTypes``)
and its field row (``PenSchema/woodcaseFields(for:)``) — `NaturalPathTableTests` fails on
a field row with no natural path. Then its
``PenMetadata/WoodcaseKey/group``, its ``PenMetadata/WoodcaseKey/shape`` (what an
authored value is held to), a ``PenMetadata/WoodcaseKey/summary``, and an
``PenMetadata/WoodcaseKey/oldSpelling`` only if files from before the namespace carry it
— a new key has none. Reading, writing, the authoring check, `woodcase schema postit`
(for a note key), the `metadata-old-style` lint and `woodcase migrate` all follow from
the case.

### Old spellings

Files written before the namespace are still read — a deliberate exception to the build
stage's "no backward compatibility", because Ben has internal files that use them:

- **The code-gen keys** with an underscore, at the top of `metadata`: `_props`, `_role`,
  `_states`, `_action`, `_scroll`. Read wherever they appear.
- **The post-it keys**, bare, beside `metadata.type: "postit"` (the old marker, read as
  `woodcase.type: postit`, and rewritten to `type: "woodcase"` when it moves in): `state`, `author`, `leaf`, `stage`, `copiedFrom`.
  A bare `tint` there, like `woodcase.tint`, is not a key any more: reading a file moves it
  into the note's `color` (<doc:PenPostItConvention>, *Color*).
  Read only on metadata that is a post-it's — `type: "postit"`, or a `woodcase.type` —
  because anywhere else a bare `author` is someone else's key.

Where both spellings are written, `woodcase.*` wins. A post-it's legacy `kind`
(`question`, `answer`, `reference`) is no longer part of the convention: it is left as
written and nothing reads it. A plain note's `state` is no longer drawn either — only
comments have one (Ben's ruling, 2026-10-11) — but `state` is still a live key,
so a bare one still moves into the namespace like any other; the `note-state` lint
(<doc:WoodcaseLint>) names one on a plain note, and nothing drops it.

**A write converts what it touches.** An authored metadata write — a `set`, deep key or
whole object, a session edit's deep key, and every node of an `add` or `replace` subtree — stores the Woodcase keys
it changes under the namespace only
(``NodePropertyCodec/storingWoodcaseKeysInNamespace(_:replacing:)``): a key written in
the namespace removes its old spelling, and a key written under its old spelling
(`common.metadata._role=button`, a legacy post-it's `common.metadata.state=resolved`)
lands in the namespace. A deep key into a namespaced key whose value still lives under
its old spelling (`codegen.props.caption=…` beside an old `_props`)
moves that value in first, so the entry merges with it. Keys the write leaves alone keep
their spelling, so a write never rewrites more than it names.

**A deep-key read sees what a write would touch.** `tree --props` and `find` read a deep
key through the same accessor (``NodePropertyCodec/deepValue(in:at:of:)``):
`common.metadata.woodcase.leaf` answers from either spelling, and an old spelling such as
`common.metadata.leaf` reads the namespaced value exactly where a write to it would land
in the namespace — on a `type: postit` object, or one that names its `woodcase.type` —
and the bare key as written anywhere else.

**`woodcase migrate`** converts a whole file at once — current format version or not —
as one ordinary, logged and undoable edit
(``EditableDocument/oldStyleWoodcaseKeyMigration()``,
``PenFileTransaction/moveOldStyleWoodcaseKeys(at:identity:log:timeout:effect:isolation:)``).
`woodcase lint --severity notice` names a node's old spellings first, as
`metadata-old-style` (<doc:WoodcaseLint>). Override patches inside a `ref`'s
`descendants` are not rewritten.

### Merging per key

Both merges resolve metadata per **entry** rather than as one value: each top-level key
of the object, except `woodcase`, which splits one level deeper — each key under it is
its own entry (``NodePropertyCodec/metadataEntries(of:)``). So two people changing one
note's stage and its author both keep their edit.

- **The CRDT** replicates a metadata change as one LWW write per changed entry, at the
  entry's path (`common.metadata.type`, `common.metadata.woodcase.stage`), never the whole
  object, so a whole-object write never races an entry write. A removed entry writes
  `null`; an object or namespace a write empties is removed.
- **The three-way merge** takes an entry only theirs changed, keeps ours where both
  changed it differently, and reports that as a ``MergeConflict/Subject/property(nodeID:path:)``
  at the entry's path (<doc:MergingDocuments>).

Below an entry a value is whole: two edits to different parameters inside
`codegen.props` are one entry both sides changed. A key holding `.` or `%` is
percent-escaped in an entry path (`%2E`, `%25`).

### Writing one entry from an app

A ``DocumentSession`` edit takes the same paths as `woodcase set`: an
``EditOperation/setProperties(_:)`` of `kind.spans` (or `null`, to remove it) — or of a
deep key such as `common.metadata.woodcase.stage` — is folded onto the node's metadata by ``NodePropertyCodec/folding(_:onto:)``
when it is normalized (``EditOperation/normalized(in:)``), the one fold the batch planner
also runs, so it follows every rule above. A metadata write is then entry by entry
throughout:

- **Keys.** It stamps one ``ChangeKey/property(node:path:)`` per entry it changes, at the
  entry's path — the key a collaborator's replicated entry write stamps — so the two meet.
- **Undo.** Its inverse is one guarded step per entry (``EditableDocument/granularInverse(of:)``).
  Undo restores each entry exactly, old spelling and missing `type` included, and keeps
  an entry another author has written since (``CommittedChange/kept``), restoring the
  rest around it (``GuardedInverse/resolved(in:)``).
- **Replay.** Each step also carries the whole object as it stands after the steps
  before it, so an activity row's inverse or a batch's undo, replayed on the document
  the write left, restores it exactly.

## Topics

### The namespace

- ``PenMetadata``
- ``PenMetadata/woodcaseNamespace``
- ``PenMetadata/woodcaseType``
- ``PenMetadata/WoodcaseKey``
- ``PenMetadata/subscript(woodcase:)``
- ``PenMetadata/textSpans``
- ``PenMetadata/oldStyleWoodcaseKeys``
- ``PenMetadata/migratingOldStyleWoodcaseKeys()``

### Writing and migrating

- ``NodePropertyCodec/storingWoodcaseKeysInNamespace(_:replacing:)``
- ``NodePropertyCodec/storingWoodcaseKeysInNamespace(in:current:)``
- ``EditableDocument/oldStyleWoodcaseKeyMigration()``
- ``PenFileTransaction/moveOldStyleWoodcaseKeys(at:identity:log:timeout:effect:isolation:)``

### Natural paths

- ``PenMetadata/WoodcaseKey/naturalPath``
- ``PenMetadata/WoodcaseKey/naturalPathTypes``
- ``PenMetadata/WoodcaseKey/propertyPath``
- ``PenMetadata/WoodcaseKey/init(naturalPath:)``
- ``PenMetadata/WoodcaseKey/init(storagePath:)``
- ``NodePropertyCodec/naturalCommonPaths``
- ``NodePropertyCodec/naturalCodegenPaths``
- ``NodePropertyCodec/naturalNotePaths``
- ``PenMetadata/WoodcaseKey/storagePathRule``
- ``PenMetadata/WoodcaseKey/StoragePathRule``
- ``PenMetadata/WoodcaseKey/noteTypes``
- ``NodePropertyCodec/naturalStoragePath(of:)``
- ``NodePropertyCodec/writesMetadata(at:on:)``
- ``NodePropertyCodec/naturalKey(of:on:)``
- ``NodePropertyCodec/naturalValues(of:)``
- ``NodePropertyCodec/checkNoStoragePaths(_:nodeID:)``
- ``NodePropertyCodec/foldingNaturalOverrideKeys(_:unset:onto:)``
- ``PenMetadata/overlaying(_:onto:)``
- ``PenMetadata/instanceRoot(of:under:)``
- ``NodePropertyCodec/writesNaturalPath(_:on:)``
- ``NodePropertyCodec/storingNaturalPaths(_:on:)``
- ``PenMetadata/WoodcaseKey/writtenThrough``
- ``NodePropertyCodec/effectsPath``
- ``NodePropertyCodec/spreadField``
- ``NodePropertyCodec/presentedValue(at:of:)``
- ``NodePropertyCodec/showsShadowSpread(_:)``
- ``NodePropertyCodec/restatingShadowSpreads(_:on:)``
- ``PenEffect/spreadField``
- ``PenNode/blendMode``
- ``PenNode/blendedTypes``
- ``PenNode/connectionStyle``

### Merging

- ``NodePropertyCodec/MetadataEntry``
- ``NodePropertyCodec/metadataEntries(of:)``
- ``NodePropertyCodec/metadataEntryWrites(from:to:)``
- ``NodePropertyCodec/metadataEntryPath(_:)``
- ``NodePropertyCodec/settingMetadataEntry(_:at:on:)``
