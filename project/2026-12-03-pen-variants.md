# How Pen resolves component variants (2026-12-03)

Author: Claude (Sonnet 5.5), for Ben. Job leaf `9e4wpO`.

Evidence: headless `pen` CLI 0.3.22. Fixtures: `scripts/gen-variants-probe` writes
`Tests/WoodcaseTests/Fixtures/variants-*.pen`; `scripts/pen-resolved <file>` writes Pen's
answer with instances expanded, and with `--export <id,...>` its 1x PNGs. Pen's own prose is
`read_skill({ path: "execute.md" })` (Insert and Update).

## What Pen does

| Case | Pen |
|---|---|
| Axis omitted, or value undeclared | The axis's first value |
| Variant omitting an axis, or `reusable: true` | Matches any value |
| Undeclared axis or value on a variant | Dropped on load |
| No match | The first variant in document order |
| Set with no variants | Removed on save; a ref to it is invalid |
| Variant under a plain frame in the set | A variant; a nested set's are its own |
| Disabled variant | Still matched; the instance is disabled |
| Ref to a variant | Becomes a ref to the set with the variant's values, replacing `ref.variant` |
| `Copy` of a set, or of a variant | An instance of the set: the default one, or one asking the variant's values |
| `Copy` of a variant into its own set | A new variant: an independent copy with the same values |
| `variant` on an alias of a set, or on a nested instance override | Replaces the whole map, `{}` included (Pen's own save then drops an empty one) |
| Variant that is a `ref` to another set | Always what it asks |
| Axis-map `reusable` outside a set | Saved as `true` |
| Ref to the set (or a sibling variant) inside a variant | A cycle; Pen refuses to open the file |
| Override key the drawn variant lacks | Carried to the only node with the same name; for a path, the first step only. Not carried from nodes inside another variant's nested instances. Same-name-path alone does not carry |
| Two keys reaching one node after a switch | Order of the JSON decides |
| Set's `theme` | Not inherited by instances; a variant's own is |
| Imports | `L:set` and `L:variant` work; override keys carry |

## Where Woodcase differs

- Two keys reaching one node: the written one wins, since a JSON object has no order here.
- Pen places an instance of any component that a flex parent lays out, and that writes no
  `x`/`y`, at the component's laid-out place in that parent. Woodcase matches this for variants
  inside their set only (*Position*, below); a plain component, or an alias, in a flex frame
  keeps its written position.
- Pen reports a rect for a disabled node in a flex flow; Woodcase's layout gives it none.
> Corrected 2026-12-03 (leaf `MQu2CX`): Woodcase used to lay a set out apart from its ancestors (an ancestor's `theme`: Pen 70, Woodcase 50; `fill_container` with `justifyContent: end`: Pen 350, Woodcase 50; tall with `alignItems: end`: Pen (50,70), Woodcase (50,0), `pen-resolved`). It now lays out the top-level node the set sits in, and matches all three (`VariantReviewProbeTests`).
- An instance inside a set that writes no position moves what the set lays out after it (a
  group variant holding one, `gap` 100 in the set it places: 190). Woodcase places it in every
  document. Pen (`pen` 0.3.22) does only when the placed set is declared first in the file;
  declared after, it lays the outer set out with the instance at 0 (50) and never relays it,
  though the instance itself still reports 140 and overlaps what follows. A three-set chain
  answers 260 declared deepest first and 30 declared outermost first
  (`scripts/pen-resolved`). Pen refuses to open sets that place each other. Decision (claude,
  2026-12-03): answer the same in either order rather than copy the overlap. Tests:
  `VariantNestedPlacementTests`.

> Corrected 2026-12-03 (leaf `xKDPh6`): this list first said Woodcase placed an unpositioned
> instance of a variant set at the variant's written position. It now matches Pen.

## Position (probed 2026-12-03, `variants-place.pen`)

An instance's `x` and `y`, each when unwritten, are those of the node it draws (the variant, or
the component an alias names) in that node's own parent, not the set's own position:

| The node drawn | Position taken |
|---|---|
| Placed by a flex parent (a set, or a wrapper in it) | Its laid-out anchor, whatever it wrote; a turned or flipped node's anchor, not its bounds |
| In a `layout: "none"` parent, a group, or `layoutPosition: "absolute"` | Its written value, else 0 |
| Disabled | Its written value, else 0 |
| A `ref` that writes none | What it takes from its own target |

The set's own `theme` and gap apply. Instance overrides (a width) do not move it. The same holds
for instances anywhere, on any page; one in a flex flow is placed by that flow. Seen too: a
`ref` writing `layoutPosition: "absolute"` leaves its parent's flex, which Woodcase ignored until
this leaf.
- Seen while probing and not variant-specific, so left alone: Pen draws a ref to a node that
  is not reusable; `tree --expand` lists a component's children for a ref that writes
  `children` of its own; a `descendants` key inside an override entry is ignored by Pen.

## Authoring (leaf `8J3DGk`)

Authored writes refuse what Pen would drop or rewrite: axes off a set, axis values outside
one, undeclared values, an empty or repeating axis, and `variant` on a `ref` to anything but
a set (a `ref` to a variant included). So is a move that takes axis values out of their set,
or into one that does not declare them. Only what the writer newly says is checked: a copy or
a detach carries what the file holds (`EditOperation.InsertNode.Origin`), and merges,
undo and redo are exempt. Removing a value a variant or `ref` still asks for is allowed and
left to `lint` (`variant-undeclared`).
