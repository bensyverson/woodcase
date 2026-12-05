# Code generation for variants sets (2026-12-04)

Author: Claude (Opus 5.5), for Ben. Container leaf `cingnv` (Variants: code generation), under `DYkuNG` (Pen 2.0: format 2.26 support).

## Why

Pen 2.0 draws a component's versions as a **variants set**: a `variants` node that declares axes (`reusable: {"size": ["regular", "large"], "state": ["default", "hover"]}`), with one reusable child per version, each asking for axis values. An instance is a `ref` to the set with the values it wants (`variant: {"size": "large"}`). Today code generation leaves a set out and **inlines** every instance of one (DocC `PenCodeGen.md`, *Variants sets*; `CodeGenVariantSetRefTests`). Designers will draw their component states this way, and Ben's ruling on `7u1UeS` makes a size change a designer-drawn variant, so woodcase-app's last four inlined copies (`wi1`..`wi4`, a large PencilListItem thumbnail) wait on this work.

How Pen resolves sets (matching, defaults, override keys carried by name) is in [2026-12-03-pen-variants.md](2026-12-03-pen-variants.md); Woodcase reads it in `ComponentVariantSet` (`Sources/Woodcase/Variants/`).

## Decisions

1. **One component per set**, named by the set's name, like any reusable node. A set nested inside a variant keeps its own component.
2. **The state axis (Ben, 2026-12-04).** On a component with a `codegen.role`, an axis whose values after the first are all state names `RoleStateMapping` knows for that role (`hover`, `pressed`, `disabled`, `focused`, a toggle's `on`, a select's `open`, …) is the **state axis**. It is not a parameter: its variants are the component's designer-drawn states, fed into the same `StateDefinition` machinery as `{Name}:{state}` siblings, so the generated control reacts by itself (SwiftUI's `PenControlState` faces, React's `states.css`). Its first value is the resting state, whatever its name. A state the designer did not draw for some parameter values falls back to that resting variant plus the smart default. Rejected: every axis a plain parameter. It is simpler, but a drawn hover would not react to the pointer. At most one state axis: if two qualify, the first declared is the state axis and the other is a parameter, with a warning. Without a role there is no state axis.

   > Corrected 2026-12-04 (leaf `EGoxAv`, `2073a05`): the model reads a set's axes as an unordered map, so declaration order is lost. When two axes qualify, the first **by name** is the state axis. Honoring declaration order would need the parser to keep the axis order.
3. **Every other axis is a typed parameter**: a SwiftUI enum (`Size`, cases from the values) and a React string-literal union. Its default is the axis's first value, so a call writes only the axes that differ.
4. **Dispatch follows Pen's matching.** For given parameter values, the body draws the variant `ComponentVariantSet.match` would pick: the first variant in document order whose values the request meets, where a variant leaving an axis out matches any value, and the first variant when none matches. Emitted as one case per resting variant in document order, with a wildcard for an omitted axis, then a default case that draws the first variant. A variant no request can reach (`ComponentVariantSet.shadower(of:)`) is left out, with a warning.
5. **Each variant draws its own tree.** Structurally different variants need no diff to dispatch between them: SwiftUI draws one face per variant (as it already draws designer states from their whole frame), and React writes a render function per variant behind the dispatch (as it already does for structural states). State variants are attached to the resting variant with the same parameter values. In React they are diffed against that variant into CSS, as states are today, and in SwiftUI they become its state faces.
6. **Props.** `codegen.props` on the set node, or on its first variant when the set declares none, binds by name path in every variant. Pen carries override keys between variants by name, so one path names the same part in each. A prop is typed from the first variant where its path resolves (plus the instance reading `OCAphq` added for images). A path that resolves in no variant is dropped with a warning.
7. **The role** is read from the set node's `codegen.role`, else from its first variant's root.
8. **Instances.** A `ref` to the set, or to one of its variants (which Pen reads as the set with that variant's values), is a call with an argument per parameter axis that differs from the default. Overrides are judged as today (`InstanceOverrides`) against the variant the instance draws, with the props bound in that variant. An instance asking for a non-resting state value pins that state where the target can say so: in SwiftUI, `.penControlState(...)` for an interaction and the `variant:` argument for an attribute state. Where it cannot, it inlines, with a warning. Each emitter's leaf decides its own spelling.
9. **Previews and the catalog** show every resting variant (one specimen per parameter combination that draws a distinct variant), each with its states, the same way states are shown today.
10. **`{Name}:{state}` siblings** keep working for plain components. A set is not merged with siblings named like it; when both exist, the siblings are ignored with a warning.

## Order

The shared analysis comes first (`cingnv-1`): both emitters read what it produces, and it adds the shared fixture. Then the SwiftUI and React emitters run in parallel, since they own disjoint folders (`CodeGen/SwiftUI/`, `CodeGen/React/`) and their own golden suites. The woodcase-app change closes the plan and lets `7u1UeS` close.

Imported 2026-12-04 under `cingnv`; the tracker holds the current version of each leaf.

```yaml
tasks:
  - title: "Variant sets: shared analysis of a set as one component"
    ref: cingnv-1
    desc: |
      Why: code generation inlines every instance of a Pen 2.0 variants set (DocC PenCodeGen.md, "Variants sets"). Both emitters need one target-neutral reading of a set before they can emit it. Design and rulings: project/2026-12-04-variant-set-codegen.md (decisions 1-8, 10). Read it first; decision 2 is Ben's ruling and is not to be reopened.

      What: ComponentAnalyzer yields one ComponentDefinition per variants set (it skips sets today, ComponentAnalyzer.collectComponents). The definition carries, target-neutrally: the parameter axes (name, values, first the default); the state axis, when the role makes one (decision 2); the resting variants in dispatch order, each with the axis values it asks for (omitted axes as wildcards) and its tree; each resting variant's state variants as StateDefinitions, built as {Name}:{state} siblings are today (NodeDiffer deltas, isStructural, variantNode) with smart defaults filling the gaps; the props bound per variant by name path (decision 6); the role (decision 7). Instance resolution (InstanceOverrides, PageAnalyzer, and wherever a ref is judged call-or-inline) reads a ref to a set, or to one of its variants, as the set with axis values. It judges the overrides against the variant drawn, and exposes the arguments: parameter axes that differ from the default, and a pinned state.

      Seams: Sources/Woodcase/CodeGen/ (ComponentAnalyzer, ComponentDefinition, InstanceOverrides, PageAnalyzer, StateDefinition), Sources/Woodcase/Variants/ (ComponentVariantSet: match, shadower). Until each emitter opts in, its output must not change: keep both emitters inlining set instances, so every existing golden stays byte-identical. The emitter leaves remove that gate in their own folders.

      Also add the shared fixture both emitter leaves use: Tests/WoodcaseTests/Fixtures/codegen-variant-sets.pen (format 2.26). It holds a button-role set with axes size [regular, large] and state [default, hover, pressed], where some (size, state) pairs are not drawn; a role-less set whose two variants differ in structure (one has an extra child); a variant omitting an axis; a shadowed variant; codegen.props on the set; and a page with instances asking defaults, a non-default size, a pinned state, a ref to a variant node, and an override no prop carries. Produce Pen's own exports of its boards for the render comparisons the emitter leaves run (scripts/pen-resolved --export, see project/2026-12-03-pen-variants.md).

      Out of scope: any emitted code (SwiftUI and React leaves), docs beyond the analyzer's own DocC symbols, woodcase-app.

      Risks: InstanceOverrides judges a ref against "the component's tree"; a set has one tree per variant, so every caller that reads sourceNode needs the drawn variant instead. Find them all, and grep Penumbra and RapidPro for any public symbol you change.
    criteria:
      - "A set yields one definition with its parameter axes, state axis, resting variants in dispatch order and state definitions (analyzer tests over codegen-variant-sets.pen)"
      - "An instance of a set resolves to its drawn variant, with arguments for differing axes and a pinned state, and its overrides judged against that variant (tests)"
      - "Every existing React and SwiftUI golden is unchanged, and swift build --build-tests prints no warnings"
      - "codegen-variant-sets.pen and Pen's exports of its boards are committed"
  - title: "Variant sets: SwiftUI emits a set as one view with enum parameters and state faces"
    ref: cingnv-2
    blockedBy: [cingnv-1]
    desc: |
      Why: woodcase-app's PencilListItem becomes a set (Ben's ruling on 7u1UeS: a size change is a designer-drawn variant), and every Pen 2.0 file that draws states as a set should generate a working control. Design and rulings: project/2026-12-04-variant-set-codegen.md; decision 2 is Ben's and is not to be reopened.

      What: for a set definition (from cingnv-1), the SwiftUI emitter writes one view. It has a nested enum per parameter axis, with a parameter defaulting to the first value, and a body that switches on the parameter values in dispatch order (decision 4) to draw one face per resting variant. Each face has its state faces from the state axis, drawn through the existing PenControlState machinery (SwiftUIComponentScope+Faces, SwiftUIEmitter+States), so hover and press react by themselves. A ref to a set is a call with arguments for the differing axes. A pinned interaction state is .penControlState(...), and an attribute state is the variant: argument. Otherwise it inlines with a warning, as today. Previews and the catalog show each resting variant with its states (decision 9). Remove the set gate in the SwiftUI emitter only.

      Seams: Sources/Woodcase/CodeGen/SwiftUI/ and its tests and goldens. Do not touch Sources/Woodcase/CodeGen/React/ (another agent owns it) or the shared analyzer except to report a gap back. Update the SwiftUI parts of DocC PenCodeGen.md (the SwiftUI sections, and the "Variants sets" paragraph's SwiftUI half) and the codegen help topic's SwiftUI lines.

      Risks: the ideal-size rule (a fixed root size is the view's ideal size) now differs per variant; the frame at a call must size the variant the call draws.
    criteria:
      - "codegen-variant-sets.pen generates SwiftUI that type-checks, with goldens reviewed"
      - "A render comparison per resting variant and per drawn state, against Pen's exports, is within the bound the existing SwiftUI render tests use"
      - "An instance of a set is a call, not an inlined copy, unless an override no prop carries forces the copy (test)"
      - "No new warnings; DocC and help updated"
  - title: "Variant sets: React emits a set as one component with union props and state CSS"
    ref: cingnv-3
    blockedBy: [cingnv-1]
    desc: |
      Why: as for SwiftUI. A set of states should give a working React control, and a set of sizes a typed prop. Design and rulings: project/2026-12-04-variant-set-codegen.md; decision 2 is Ben's and is not to be reopened.

      What: for a set definition (from cingnv-1), the React emitter writes one component. It has a string-literal union prop per parameter axis, defaulting to the first value, and dispatches to a render function per resting variant in dispatch order (decision 4), reusing the structural-state dispatch. Each resting variant's state variants go into states.css as states do today, so hover and press work with no caller code. A ref to a set is a call with props for the differing axes. A pinned state is spelled however the existing React state machinery can pin one; where it cannot, the instance inlines with a warning. The kit page shows each resting variant and its states (decision 9). Remove the set gate in the React emitter only.

      Seams: Sources/Woodcase/CodeGen/React/ and its tests and goldens (regenerate with UPDATE_GOLDEN=1 swift test --filter "ReactEmitter.*Tests", then read every rewritten golden). Do not touch Sources/Woodcase/CodeGen/SwiftUI/ (another agent owns it) or the shared analyzer except to report a gap back. Update the React parts of DocC PenCodeGen.md (React sections, and the "Variants sets" paragraph's React half) and the codegen help topic's React lines.

      Risks: states.css keys a state to the component; with several resting variants, a state's CSS must apply only to the variant drawn.
    criteria:
      - "codegen-variant-sets.pen generates React whose goldens are reviewed"
      - "A WebKit render comparison per resting variant and per drawn state against Pen's exports is within the bound ReactRenderWebViewTests uses (needs a 2x host, as the existing WebKit tests do)"
      - "An instance of a set is a call, not an inlined copy, unless an override no prop carries forces the copy (test)"
      - "No new warnings; DocC and help updated"
  - title: "Variant sets: woodcase-app's PencilListItem gains a large variant"
    ref: cingnv-4
    blockedBy: [cingnv-2, cingnv-3]
    desc: |
      Why: Ben's ruling on 7u1UeS (2026-12-04): a prop does not carry geometry; the wish list's larger thumbnails are a designer-drawn variant. This leaf closes 7u1UeS's last criterion.

      What: in Tests/WoodcaseTests/Fixtures/woodcase-app.pen, PencilListItem (CTtGi) becomes a set with axis size [regular, large]. The large variant's Thumbnail is 52 x 52 with corner radius 10. Instances keep ref CTtGi by giving the set that id. wi1..wi4 ask size: large and drop their thumbnail size and radius overrides. Make the edit with the repo's own build (.build/debug/woodcase), not the Homebrew one (0.1.5 predates sets). Regenerate SwiftUI and React goldens, read them, and count `woodcase: inlined from` in the generated SwiftUI (expect 0).

      Out of scope: any other fixture change.
    criteria:
      - "woodcase generate swiftui on woodcase-app.pen writes no inlined copies; React goldens reviewed"
      - "Goldens, compile tests and a render comparison per variant for a two-axis set pass in both targets (cingnv's own criterion, checked across the three leaves above)"
```
