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
- Pen places an instance with no `x`/`y` at its variant's laid-out place in the set. Woodcase
  uses the variant's written position. Probes write positions.
- Seen while probing and not variant-specific, so left alone: Pen draws a ref to a node that
  is not reusable; `tree --expand` lists a component's children for a ref that writes
  `children` of its own; a `descendants` key inside an override entry is ignored by Pen.
