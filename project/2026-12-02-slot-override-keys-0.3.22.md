# Slot override keys under Pen 0.3.22: one key per node (2026-12-02)

Author: Claude (Sonnet 5.5), leaf `1jX96H`. Replaces rules 1–4 of
[2026-09-26-slot-override-keys.md](2026-09-26-slot-override-keys.md), measured with CLI 0.3.9.

## The rule

**Pen keeps exactly one `descendants` key for each node, and deletes every other spelling
when it saves.** A dropped key also draws nothing. Often there is no log line: the path keys
into slot content vanish silently.

Read the key from the component the instance places:

- A node **that component wrote** is its **bare id**: its own tree, the content it writes into
  a nested instance's slot (`children` in that instance's `descendants`, or on the nested `ref`
  itself), and into slots inside that, however deep.
- **Any other node** is the key of the innermost instance around it, `/`, then its id.
  Equivalently: take the expansion path (every instance id down to the node, then the node) and
  start it at the last step the component wrote.
- A **component root** has no key, at any depth. The instance's own properties override it.
- Content an instance writes into a slot **itself** still takes no key (rule 5, unchanged).

A node written **in place of another** is keyed by its own id, and counts as written by
whoever wrote the entry (see *Replacements and fills by Pen's key* below).

Since a node has one key, rule 4 (two keys naming one node) has nothing left to decide: the
other spelling is simply not a key.

## What Pen draws and what Woodcase now does

`pen` CLI 0.3.22 headless, sandbox off. Verdicts are from the exports (pixel colors) and the
re-save, which agree on every row. Both fixtures are committed with Pen's re-save and exports:

```
scripts/pen-oracle Tests/WoodcaseTests/Fixtures/slot-override-keys.pen --scale 1 --accept-invalid --no-layout
scripts/pen-oracle Tests/WoodcaseTests/Fixtures/slot-override-key-forms.pen --scale 1 --accept-invalid --no-layout
```

Woodcase now matches Pen on every row: it draws what Pen draws, writes only the kept form,
keeps a dropped key in the file as written, and `lint` reports it
(`override-target-not-found`, naming Pen's key).

`slot-override-keys.pen`: `Scr01` places `Ins0A` (a `Slot1` instance) and writes into its
`Hole1` slot `Inj1`, a frame `InjF` holding `Deep`, and `InsB` (a `Slot2` instance) whose slot
it fills with `Inj3`.

| Artboard | Key(s) | Pen 0.3.22 | Pen 0.3.9 | Woodcase before |
|---|---|---|---|---|
| bare-injected (To000) | `Inj1` | kept, drawn | kept | drew |
| path-injected (To001) | `Ins0A/Inj1` | **dropped** | drawn, re-saved bare | drew |
| bare-and-path (To002) | `Inj1` blue, `Ins0A/Inj1` green | bare drawn, path **dropped** | path drawn | drew the path |
| bare-and-path-no-merge (To003) | `Inj1` height, `Ins0A/Inj1` fill | bare drawn, path **dropped** | path drawn | drew the path |
| bare-nested-plain | `Pln01` (nested component's own) | dropped, logged | dropped | drew nothing |
| bare-injected-deep, -ref, -twice, -replace | `Deep`, `InsB`, `Inj3`, replacement | kept, drawn | kept | drew |
| path-injected-twice (To009) | `Ins0A/InsB/Inj3` | **dropped** | drawn | drew |
| path-skips-injected-ref (To010) | `Ins0A/Inj3` | **dropped** | drawn | drew |
| path-from-injected-ref (To011) | `InsB/Inj3` | **dropped** | drawn | drew |
| path-injected-deep (To012) | `Ins0A/Deep` | **dropped** | drawn | drew |
| path-through-injected-frame (To013) | `InjF/Deep` | **dropped** | drawn | drew |
| path-ref-injected-frame (To014) | `Ins0A/InjF/Deep` | **dropped** | drawn | drew |
| path-ref-then-slot (To015) | `Ins0A/Hole1/Inj1` | **dropped** | drawn | drew |
| path-slot-first (To016) | `Hole1/Inj1` | dropped, logged | dropped | drew nothing |
| path-plain-frame (To017) | `PF1/PX1` | **dropped** | drawn | drew |
| outer-bare, outer-short-path | `Inj2`, `Mid01/Inj2` | dropped, logged | dropped | drew nothing |
| outer-full-path | `Mid01/Ins2A/Inj2` | kept, drawn | kept | drew |
| bare-ref-children | `RtC` | kept, drawn | kept | drew |

`slot-override-key-forms.pen` (new): forms the first fixture did not cover.

| Artboard | Key | Pen 0.3.22 |
|---|---|---|
| nested-own, nested-slot-frame | `Ins0A/Pln01`, `Ins0A/Hole1` (nodes of the nested component) | kept |
| injected-ref-own-short | `InsB/Hole2` (a node of the instance the component wrote into a slot) | kept |
| injected-ref-own-long | `Ins0A/InsB/Hole2` | dropped |
| injected-ref-as-path | `Ins0A/InsB` | dropped (`InsB` is the key) |
| outer-injected | `Out9/Ins0A/Inj1` (seen from a component placing `Scr01`) | kept |
| outer-injected-short | `Out9/Inj1` | dropped |
| outer-injected-ref-own | `Out9/Ins0A/InsB/Hole2` | kept |
| outer-injected-ref-own-short | `Out9/InsB/Hole2` | dropped |
| nested-slot-in-holder, nested-slot-deep | `Mid08/Ins7/J7`, `Mid08/Ins7/D7` | kept |
| nested-slot-skips-holder, nested-slot-frame-step | `Mid08/J7`, `Mid08/Ins7/F7/D7` | dropped |
| nested-slot-fill | `Mid01/Ins2A/Hole1` writing `children` | kept |
| nested-instance | `Mid/Dot` (a nested component's instance) | kept |
| nested-instance-root, nested-component-root, own-root | `Mid/Dot/Red`, `Mid/Bar`, `Slot1` | dropped |
| framed-instance / framed-instance-long | `R5/Pln01` / `F5/R5/Pln01` | kept / dropped |
| alias-bare / alias-path | `Pln01` / `Ali/Pln01` on an alias component | kept / dropped |
| repointed-replace-path | `Tab01` replaced by another instance, then `Tab01/Lbl02` | replacement kept, path dropped |

Before this change Woodcase's render of this fixture differed from Pen's on `injected-ref-as-path`,
`framed-instance-long`, `nested-slot-frame-step` and `own-root` (it drew keys Pen drops) and on
`injected-ref-own-short` and `outer-injected-ref-own` (it did not draw keys Pen keeps):
`swift test --filter SlotOverrideKeysSnapshotTests` with the fixtures on the old code. The
`repointed-replace-path` replacement places its instance at 0,0, so the export stays on the board.

## Replacements and fills by Pen's key (leaf `J0qblk`, review revb)

A node written **in place of another** (a `descendants` entry naming `type`) is a node like
any other: its key spells **its own id**, and whoever wrote the entry wrote it. The replaced
node's id is no longer a key, though an address, and the expansion, still spell it. A
`children` fill or a replacement a component writes under Pen's key for a node of a nested
instance, however deep, is applied, and what it writes is that component's own.

Verdicts are `slot-override-replacements.pen`, one artboard per row, from Pen's exports and
re-save, which agree:

```
scripts/pen-oracle Tests/WoodcaseTests/Fixtures/slot-override-replacements.pen --scale 1 --accept-invalid --no-layout
```

| Written by | Instance key | Pen 0.3.22 |
|---|---|---|
| a component replaces `Xx` of a nested instance `Mm` with an instance `Xe` | `Xe`, `Xe/Ee1` | kept |
| | `Mm/Xx`, `Mm/Xx/Ee1`, `Mm/Xe/Ee1` | dropped |
| seen from a component placing that one as `Pp` | `Pp/Mm/Xe`, `Pp/Mm/Xe/Ee1` | kept |
| | `Pp/Xe/Ee1` | dropped |
| a frame replacement `Xr` holding `Yy` | `Xr`, `Yy` | kept |
| | `Nn/Xx`, `Nn/Yy` | dropped |
| a frame replacement holding an instance `Rr` | `Rr`, `Rr/Ee1` | kept |
| | `Fx/Rr/Ee1` | dropped |
| a component replaces another's replacement `Xe` with `Zr` | `Zr` | kept |
| a component fills another's frame replacement `Xr` with `Wy` | `Wy`, `Q8/Nn/Xr` | kept |
| a component fills a nested instance's slot under `InsB/Hole2`, writing `Wr9` | `Wr9` | kept, drawn |
| | `Out9/Ins0A/InsB/Wr9` | dropped |
| a component fills a frame injected deeper, by that frame's id | the new child's bare id | kept, drawn |

A replacement that reuses an id already in the file is a duplicate id, which Pen renames;
it was not probed further.

`PenOverrideKeyResolver` applies every map it walks past, so it places these nodes where the
expansion does, and holds each one's expansion path beside its key: that is the one mapping
between an address and a key. An entry under a spelling Pen drops is left byte for byte by a
detaching delete and by slot writes, which succeed beside it; a refusing delete still counts
an instance it writes. A stored instance that is itself detached goes whole, dropped entries
included.

## Nodes an alias writes (leaf `TnQVl2` session)

An alias component (`Ali`, a reusable `ref` to `Slot`) that fills `Slot`'s `Hole` with a slot
frame `Xx` gives `Xx` a key: Pen draws and keeps `{"Xx": …}` written on an instance of `Ali`,
stored or inside another instance's fill.

```
scripts/pen-oracle Tests/WoodcaseTests/Fixtures/slot-override-alias.pen --scale 1 --accept-invalid --no-layout --out <scratch dir>
```

Woodcase drew both and judged the key dropped for deletes, so `rm --detach` of a component
written there left a `ref` naming nothing, and one of its holder detached it unreported. The
applicability test now reads the component the expansion clones
(`EditableDocument.aliasKeyResolver(ofRef:)`), and only that: a stored instance's key for a
default node the alias wrote over is dropped, as Pen drops it (issue `wWbIAG`).

Through a nested `ref` the same node is keyed under that `ref` (board `aliasNested`: a
component holds `Nn`, a `ref` to `Ali`, and its instance's `Nn/Xx` is drawn and kept).
Woodcase neither drew it nor counted it, because the key walk followed an alias chain
without applying its links (issue `Jb9RgS`).

## Deleting what an alias names (issue `ohFzpo`)

`Kay` is a component, `Ali` a reusable `ref` to it that overrides `Dot`'s fill, and `Use` an
instance of `Ali` overriding `Dot`'s width. Pen CLI 0.3.22, headless:

```
printf '%s\n' 'execute({ input: "Delete(\"Kay\")" })' 'save()' 'exit()' | pen interactive --in <file> --out <out>
```

`Ali` stays reusable under its id, holding a copy of `Kay` whose child has a new id, and
`Use` stays an instance of `Ali` with its `Dot` entry moved to that id. (Deleting `Ali`
instead repoints `Use` at `Kay` with the two maps merged.)

Woodcase made `Ali` a plain frame, stranding `Use`; collaboratively the delete threw part
way, and redo was refused. Detaching a reusable `ref` now keeps it a component and rekeys
(`ComponentRekey`; DocC EditingDocuments). Woodcase applies the same rule to a plain
detach of a reusable `ref`; Pen's plain detach was not probed.

## What Woodcase does now

- `PenOverrideKeyResolver` holds one key per node and answers nothing else.
  `PenRefExpander.OverridePlan` hands a key naming a nested component's node to the instance the
  key starts at, which may sit in slot content or in a replacement.
- **Writes.** An address still spells the expansion path (`Use/Ins0A/Inj1`). The planner stores
  Pen's key (`Inj1`), a slot fill rewrite and `SlotMap` locations do the same, and every read of
  an instance's own map looks under it (`EditableDocument+PenKeyRule`). A raw
  `EditOperation.OverrideDescendant` naming another spelling is refused.
- **Preservation.** A dropped key already in a file stays in it, byte for byte, until a person or
  Pen removes it. Writing the node again stores Pen's key beside the old entry.
- **Lint.** `override-target-not-found` names Pen's key when the dropped key's last step
  identifies one node. `pen-drops-override` (Woodcase-owned keys in `metadata.woodcase`) is
  unchanged: 0.3.22 still drops metadata in a `descendants` entry and on a `ref` node
  (`scripts/pen-validate Tests/WoodcaseTests/Fixtures/locked.pen`).

## Decisions

- **Stop drawing dropped path keys** rather than keep drawing them as a Woodcase extension. A
  path key states a clear intent, and 0.3.9 honored it, but drawing it would show content Pen
  does not, and a Pen save would then change the picture with no message. It would be worth
  keeping only if Woodcase stored such a key somewhere Pen preserves, which `descendants` is not.
- **Do not rewrite old keys automatically.** Renaming `Ins0A/Inj1` to `Inj1` is what 0.3.13 did,
  and would revive values that currently draw nowhere. A `migrate` step that does it on request
  is the option to take if real files turn out to hold many.

## Left open

- **Addresses ignore an alias's writes.** `tree --expand` of an instance of `Ali` lists
  `Hole` with no `Xx`, and `Use/Xx` resolves to nothing, though the expansion draws it.
- **Deleting an alias itself** detaches its instances into plain copies; Pen repoints them
  at the component the alias names.
- **A `ref` repoint written from outside.** An outer instance that repoints a nested `ref` by
  writing `ref` (Woodcase only: Pen strips it, below) changes which keys of that `ref`'s own
  `descendants` apply. A delete judges them against the authored `ref`, so `rm --detach`, of
  the component or of its holder, leaves a fill that only Woodcase's repointed drawing shows,
  naming a component that is gone. Pen draws nothing there.

- No verb removes a stale entry: the write guard refuses its key, so an `--unset` cannot name it.
- **Two override *properties* Pen drops, which Woodcase still applies.** Pen 0.3.22 strips `ref`
  from a `descendants` entry (a nested instance is repointed only by replacing it whole, with
  `type`) and strips `descendants` from an entry. Woodcase applies both, and so also hands a path
  into a `ref`-repointed instance to it. Found on scratch probes (`Tab01` with
  `{"ref": …, "fill": …}` keeps only `fill`; `Mid` with `{"descendants": …, "x": 3}` keeps only
  `x`). Repointing is a Woodcase feature, so this needs its own task.
- Duplicate ids resolve to the first in tree order; Pen renames them.
- A component that is an alias applies its own `descendants` by node id, as before; its path
  keys were not probed.
