# The Post-it Convention

Sized notes, and the metadata keys that give a note a type, a state, an author and a
text style, and the note's color.

## Overview

A `note` is a sticky note on the canvas. Pen's schema declares
`Note extends Entity, Size, TextStyle`, so a note carries a `width`, a `height` and the
eleven TextStyle keys (``PenTextStyleProperties``) beside its `content`, and nothing paintable —
no fill, no stroke. It is drawn in the rev 2 look (<doc:PenPostItLook>).

> Revised 2026-12-02 (leaf l7AagF): format 2.22 removed the `prompt` and `context` node
> types, and the Run queue went with them (Ben's ruling). Reading an older file turns each
> into a note colored `#AEDEFF` or `#DBDEE1` (``PenPromptContextMigrationRule``).

### Color

The paper is the note's own `color` (`kind.color`, a hex or a color variable), as format
2.26 has it; a note without one draws in Pen's `#FEE484`. Presets are ``PenPostIt/Tint``.

Woodcase used to keep it in `metadata.woodcase.tint`. Reading a file of any version moves
that into `color`, on a note, on a `ref`'s override of one, and on a note a `ref` writes
into an override or a slot; a note that already has a
color keeps both, and a tint that is no hex color stays where it is. Writing the old key
is refused with ``EditingError/noteTintRetired(nodeID:)``. Pen keeps the metadata and adds
no color when it migrates such a file, so the two differ there.

### Size

A note whose `width` or `height` is absent, or not above zero, lays out at
``PenPostIt/defaultSize`` — 200 points — on that axis. Pen saves a note it was never
given a size for as `width: 0, height: 0`, so that case matters: the default is applied
in layout (``PenPostIt/layoutSizing(_:)``), not written into the file, so `tree`, hit
testing and the renderers read one 200×200 rect while the file keeps what Pen wrote. The
`note-unsized` lint notice (<doc:WoodcaseLint>) suggests writing the size.

```bash
woodcase set board.pen Board/Sticky kind.width=240 kind.height=160
```

> Revised 2026-10-11 (leaf uAzSie, notes design decision 4): a note **grows to fit its
> text** and never shrinks below its set height; its width stays as set. So a change to its
> size, its text or its text style needs layout. See <doc:NoteMarkdown>.

> Note: Pen strips a note's own text style (and any `fill`) when it loads a file
> (`project/2026-10-11-what-pen-keeps-on-a-note.md`), so the style a note should keep
> lives in its metadata, under `woodcase.fontSize` and the other text-style keys below.

### The convention

> Revised 2026-10-11 (Penumbra `project/2026-10-11-notes-comments-and-spans.md`,
> decisions 1–3 and 8): every note is a post-it; the kinds (`question`, `answer`,
> `reference`) are gone; and every key lives under `metadata.woodcase`
> (<doc:PenMetadataNamespace>).

Every `note` is a post-it. Pen keeps arbitrary metadata keys, so the convention lives
under the Woodcase namespace, `metadata.woodcase`, rather than in properties of its own
(``PenPostIt/keys``):

| Key | Takes | Holds |
|---|---|---|
| `type` | `postit`, `comment` | What the note is (``PenPostIt/NoteType``); absent is a post-it |
| `state` | `open`, `resolved` | Whether a comment thread still asks for attention (``PenPostIt/State``). A plain note has none |
| `author` | any string | Who wrote it |
| `leaf` | any string | The task it belongs to, such as a `job` id |
| `stage` | any string | The part of the work, or the board lane, it sits in |
| `copiedFrom` | any string | On a copy, the original author, until the copier first edits it |
| `anchor` | any JSON | On a comment's first message, the node and point it is about (``PenCommentThread/Anchor``) |
| `replyTo` | any string | On a comment reply, the id of the thread's first message |
| `createdAt` | `YYYY-MM-DDTHH:MM:SSZ` | On a comment message, when it was written: ISO 8601 in UTC, to the second (``PenComment/createdAt(_:)``) |
| `fontFamily`, `fontWeight`, `fontStyle` | any string | The note's text style |
| `fontSize` | > 0, in points (as `kind.fontSize`) | The note's type size |
| `lineHeight` | > 0 and ≤ 10, a multiple of fontSize (as `kind.lineHeight`) | The note's line height |
| `letterSpacing` | any number, in points | The note's letter spacing |
| `textAlign`, `textAlignVertical` | as on a text node | The note's text alignment |
| `scale` | > 0, a scale factor | The size of the note's look — radius, padding, shadows, author line — independent of its type size; absent is 1 (``PenNode/noteScale``) |

```json
{ "type": "note", "name": "Device check", "content": "Does the scanner …",
  "color": "#C5E1A5",
  "metadata": { "woodcase": { "author": "claude",
                              "leaf": "pODcm0", "stage": "Capture" } } }
```

`woodcase schema postit` prints the same table from ``PenPostIt/keys``, and
``SchemaPostItReport`` is its machine-readable form.

**The look's scale is its own.** `scale` sizes the look, not the type: a note at 26 pt
with no `scale` draws the standard radius, padding and author line around larger letters,
and two notes of one size may set different type sizes (Ben's ruling, 2026-10-20). A
proportional scale (`woodcase scale`, Penumbra's Scale) multiplies `scale` with the box and
the type size, so the whole note grows. A `scale` that is not a number above 0 is refused
on a write and drawn as 1 from a file.

**Text-style numbers keep the text node's ranges.** `fontSize`, `lineHeight` and
`letterSpacing` carry the ``PenValueConstraint`` of the `kind.` key they stand in for
(``PenMetadata/WoodcaseKey/constraint``), so ``EditPlanner`` refuses a 0 pt or negative
type size, or a line height written in points, with ``EditRefusal/Code/outOfRange`` and
`note.fontSize` as the property — exactly as it refuses
`kind.fontSize: 0` on a text. An `add` or `replace` subtree is held to the same range
through ``PenPostIt/violation(in:comparedTo:)``. A file already holding one still
opens, and a write that leaves it unchanged passes.

**Where a note's style came from.** A note draws each text-style key from
`metadata.woodcase` first, then from its own property (a legacy file, or one Pen has
not loaded), then from the post-it default (``PenNode/noteTextStyle``). A value the
drawing skips — a type size of 0, a misspelled alignment, a string where a number
belongs — does not count. ``PenNode/noteTextStyleSource(of:)`` says which of the three
supplied the value drawn, so an inspector can show that a legacy note's 18 pt comes
from `kind.fontSize` and offer to move it into the metadata.

**Old spellings.** A note written before the namespace carries `metadata.type: "postit"` (rewritten to `"woodcase"` when its keys move in)
and its keys bare beside it (`state`, `author`, `leaf`, …). They are still read, the
namespace winning where both are written; a write moves the key it writes in, and
`woodcase migrate` moves them all (<doc:PenMetadataNamespace>). A legacy `kind` is left
as written and read by nothing.

**Authorship.** `author` is the post-it's creator. A copy keeps `author` and sets
`copiedFrom` to it; the first edit by whoever made the copy replaces `author` with their
identity and clears `copiedFrom` (Ben's ruling of 2026-10-04 on R10's "whoever edited it
after copying"). The convention types and validates both keys; performing the rewrite on
copy and edit belongs to the editing session, not to this convention.

**Comments** are notes too, one per message, at the document root: `woodcase.type:
comment`, every message carrying `author` and `createdAt`, the first message `anchor` and
`state`, each reply `replyTo`. ``PenComment`` writes them — `woodcase comment`, `reply`
and `resolve` are its CLI — so no one writes the keys by hand:

- **The anchor** is `{"node": "<id>", "x": n, "y": n}`, a point in the node's own
  coordinates, in points from its top-left, so the bubble moves and rotates with the
  node; `node` is an expanded id path (`instance/child`) on something inside a component
  instance. Without `node`, x and y are page coordinates: a canvas comment
  (Ben's session 12 ruling), on the page ``PenComment/startThread(_:anchor:author:at:id:onPage:in:)``
  is given, by default the first. A comment on a node is on the node's page.
- **A reply names the first message**, always: ``PenComment/reply(_:to:author:at:id:in:)``
  given a reply's id threads under that reply's first message.
- **`createdAt`** is ISO 8601 in UTC to the second (`2026-10-11T20:41:07Z`), validated
  when written; an edit to the text never changes it. Showing it in local time is the
  reader's business.
- **A thread whose node is gone** — deleted, or an instance child a component edit
  removed — is never rewritten. It reads as ``PenCommentThread/Placement/deletedNode``,
  which Penumbra shows only in its Comments tab, as Google Docs keeps a comment whose
  text was deleted; undoing the delete brings it back with nothing else to do.

```swift
let anchor = try PenComment.anchor(on: "Card/Button", x: 12, y: 4, in: document)
let thread = try PenComment.startThread("Too tall?", anchor: anchor, author: "ana", at: .now, in: document)
try session.submit(.local(LocalEdit(operations: [thread.operation])))  // or recorder.apply(_:)
let reply = try PenComment.reply("Fixed.", to: thread.messageID, author: "claude", at: .now, in: document)
let resolve = try PenComment.setState(.resolved, of: thread.threadID, in: document) // nil if already
```

**A plain note has no state** (Ben's ruling, 2026-10-11, Penumbra's notes design decision 8):
only comments are open or resolved, since resolving is how a conversation ends. A note's
`state` is still held to `open` and `resolved` when written, because a note becomes a comment
by its `type` and the two keys may be written in either order. One a note already carries —
Ben's files from before the ruling have them, bare or namespaced — draws nothing, and
`woodcase lint` names it as a `note-state` notice rather than `woodcase migrate` dropping it:
the value is the author's, and may say the note should be a comment. A legacy `kind` is
treated the same way, minus the notice: left as written, read by nothing.

### Listing

``PenNoteBoard`` reads a document's post-its and comment threads for listing —
what `woodcase notes` and `comments` print (<doc:WoodcaseCLI>). A thread
(``PenCommentThread``) is a first message and every reply naming it in `replyTo`, in
`createdAt` order (a reply with no time stays after the one before it in the file); its
state is typed (``PenPostIt/State``, a misspelling reading as open and kept in
``PenCommentThread/unrecognizedState``), its anchor reads as ``PenCommentThread/Anchor``,
and ``PenCommentThread/placement`` says where it sits: on a node, on the canvas, on a
deleted node, unreadable, or unanchored. A reply whose first message is gone is a thread
of its own, flagged, never dropped. ``PenNoteBoard/threads(_:)`` keeps the threads a
``PenNoteBoard/CommentQuery`` asks for — asking for mentions keeps open threads unless a
state is named — and ``PenNoteBoard/identity(_:for:)`` refuses a filter value that is a
near miss of an identity the file names.

```swift
let board = try PenNoteBoard(document: document)
for thread in board.threads(PenNoteBoard.CommentQuery(mentions: "claude")) {
    print(thread.anchor?.node ?? "-", thread.messages.map(\.firstLine))
}
```

### Reading

``PenPostIt/Metadata`` reads a note's metadata as typed values — every note has one —
and, for another node, is `nil` unless its metadata carries a convention key. Every key
is read through ``PenMetadata/subscript(woodcase:)``, so old spellings read too. Reading
is lenient, because a file is: a value the convention does not spell reads as
``PenPostIt/Metadata/Field/unrecognized(_:)`` holding what the file wrote.

```swift
if let postIt = PenPostIt.Metadata(node) {
    if postIt.type == .valid(.comment), postIt.state == .valid(.open) {
        print("open thread from \(postIt.author ?? "someone")")
    }
    let paper = PenPostIt.paperColor(of: node) // #FEE484 for a note with no color
}
```

### Writing

**Each key has a `note.*` alias, and the raw key stays the published format** (leaf
DPY8DH; `project/2026-10-20-natural-paths-for-woodcase-properties.md`). Woodcase's own
tools write and print `note.state`, `note.stage`, `note.fontSize` — `woodcase set board.pen
Nte01 note.state=resolved` — on a note
(``NodePropertyCodec/naturalNotePaths``). The convention is meant to be legible without
Woodcase, for example to an agent editing the file through Pen's own tools, so the raw
`common.metadata.woodcase.state` is written the same key and stays accepted
(``PenMetadata/WoodcaseKey/storagePathRule``): both spellings land in
`metadata.woodcase.state`, and the file never holds `note.` anything.

An agent's write is held to the convention; a file is not. A `set` of
`common.metadata` — a deep key such as `common.metadata.woodcase.state=resolved` is
folded into the whole object first, and stored under the namespace
(<doc:PenMetadataNamespace>) — and every node of an `add` or `replace` subtree go through
``NodePropertyCodec/checkAuthoredPostIt(_:on:)`` and
``NodePropertyCodec/checkAuthoredPostIts(in:current:)``. Every key of
``PenMetadata/WoodcaseKey`` is held to its ``PenMetadata/WoodcaseKey/shape``: a misspelled
type or state, a non-string author, or a font size that is
not a number is refused with
``EditingError/postItMetadataRejected(nodeID:key:value:accepted:suggestion:)`` — code
`postItMetadataRejected` — naming the spellings the key takes and, when one is close, the
one most likely meant:

```text
note.state on Board/Sticky (Nte01) takes open or resolved, but the value given is "reslved" — did you mean `woodcase set board.pen Nte01 note.state=resolved`? …
```

Only the keys a write *changes* are checked, read in either spelling. A file that
already holds a misspelling opens, and a write that leaves that key at its current value
passes, so legacy boards stay editable. A bare key on metadata that is not a post-it's
is not Woodcase's, and is never checked.

## Topics

### Notes and post-its

- ``PenPostIt``
- ``PenPostIt/Metadata``
- ``PenPostIt/keys``
- ``PenPostIt/NoteType``
- ``PenPostIt/State``
- ``PenPostIt/Tint``
- ``PenPostIt/Violation``
- ``PenTextStyleProperties``
- ``SchemaPostItReport``

### Listing notes and comments

- ``PenNoteBoard``
- ``PenCommentThread``
- ``PenNoteBoardFormatter``

### Writing comments

- ``PenComment``
- <doc:PenMetadataNamespace>
- <doc:NoteMarkdown>
- <doc:PenPostItLook>
