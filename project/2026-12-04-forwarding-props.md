# Props that forward into nested instances

2026-12-04, leaf `TrwRMy`. Author: Claude (Opus 5.5), deciding alone while Ben was away; every decision below is
mine unless marked, and each names the option passed over and when Ben would choose it.

## The problem

A component's instance that overrides something inside a *nested* instance (a card's inner button label) is always
an inlined copy today, because a `codegen.props` path never enters a `ref` (`ComponentAnalyzer.childNodes(of:)`
returns no children for a ref). Ben counted ~70 such overrides across 185 .pen files (43 fills, 16 icons, 9 texts).
The goal: `Card(buttonLabel: "Buy")`, and Card's body calls `ActionButton(label: buttonLabel)`.

Pen keys a nested override by an ID path: on an instance of Card, `descendants: {"<buttonRefID>/<labelID>":
{"content": "Buy"}}`, where `<buttonRefID>` is the ref node in Card's tree and `<labelID>` a node of ActionButton.

## Decisions

1. **A path walks through a ref by the nested component's child names.** `"Buy/Label"` in Card's `codegen.props`,
   where `Buy` is the name of the ref node in Card and `Label` a child of the component it names. `@field` works as
   before (`"Buy/Label@fill"`). A path may cross several refs. A ref to a variants set enters the variant the ref
   draws. *Passed over:* naming the inner component's prop (`"Buy.label"`), which survives renaming the inner
   node but is a second path grammar that the editing verbs, the lint and the layers panel do not speak. Ben would
   choose it if props are meant to be an API that designers name rather than a node they point at.
2. **The outer prop forwards to the inner component's prop that reads the same node and field.** If the inner
   component has none, the outer prop does not resolve: `codegen-prop-path` reports it, and the remedy is to
   declare the prop on the inner component. Codegen leaves the prop out, so an instance overriding that field is
   inlined as it is today. For a path that crosses several refs, the next component's matching prop is itself a
   forwarding prop (so every component on the way declares one). *Passed over:* inlining the nested ref in the
   outer body so the outer prop can bind the node directly. That carries the override at the cost of the very call
   this leaf exists to keep.
3. **Type from the inner prop; default from the outer component's drawing.** The forwarding prop takes the inner
   prop's type, including an image type that the inner prop's instances give it. Its default is what the outer
   component draws: the nested ref's own override of that field, if it has one, and otherwise the inner prop's
   default. The leaf's criterion says "default from the inner component"; reading the ref's override first is the
   refinement, since a Card whose button already says "Add" should default to "Add".

> **Correction (2026-12-04, at integration):** in decision 4 below, "deeper paths join every ref id" means the ID path
> holds only the ids of the refs crossed, then the leaf's id. Frames between them do not appear, because Pen keys a
> descendant by its id within the component that holds it.
4. **The override key is the ID path.** A forwarding prop's target is `<refID>/<innerID>` (deeper paths join every
   ref id), which is exactly the key Pen writes. So `ComponentDefinition.propsByNodeID` and `PropMapper` match an
   instance's override with no new matching rule, and `InstanceOverrides` counts that override as carried.
5. **The body passes the outer prop to the nested call.** SwiftUI writes `ActionButton(label: buttonLabel)`, React
   `<ActionButton label={buttonLabel} />`. The forwarded argument replaces any literal the ref's own override
   would have passed for that inner prop.
6. **React's declines carry over.** React does not declare icon, `@field` or root props (decision 3 of
   [prop fields](2026-12-04-prop-fields.md)). A forward to an inner prop that React declines is declined too.
7. **The lint and the editing verbs resolve through the same rule.** `codegen-prop-path` and `ComponentParameter`
   call the analyzer's resolver, which now needs the document's reusable nodes, so a path the lint accepts is a
   path codegen forwards.

## Out of scope

- Root padding, stroke, radius and font tweaks of a nested instance: those are variants, not props (Ben, 2026-09-28).
- Whole-node replacements in a nested instance.
- An override into a nested instance with no inner prop to forward to (decision 2).
- Nested overrides that change nothing (an `x` on a laid-out node of the inner component). Today any key into a
  nested instance is unmapped, so these inline too. That is a separate leaf: judge a nested override against the
  inner component's node.

## Landed

`TrwRMy` (forwarding) and `xwz0xZ` (no-op nested overrides), 2026-12-04. The pieces: `NestedComponents` (a path
enters a ref; a set ref enters the variant it draws), `ComponentAnalyzer.resolvePath`/`forwarding(of:...)` (the one
rule, node-space, used by the analyzer, `codegen-prop-path`, `codegen-unmapped-override` and `ComponentParameter`),
`PropForward` on `PropDefinition`, `InstanceOverrides.changedProperties` for the no-op judgment. Fixture
`Tests/WoodcaseTests/Fixtures/codegen-forwarding-props.pen`.

Choices made while building:

- A path that crosses a ref to a node the inner component has no prop for **drops the prop** from the analyzed
  component (both emitters), rather than leaving it declared with nothing wired; the lint still reports it.
- The forwarding resolution is by *node and field category* (content, fill, icon), found by resolving each of the
  inner component's declared paths, so it needs no analyzed inner component and the lint can run it.
- A nested call the SwiftUI/React emitter refuses (so the instance is inlined) cannot pass the forwarded prop on;
  both emitters warn that the outer prop reaches nothing there.

> **Correction (2026-12-04, review `fwd-review`):** warning was not enough. The outer instance stayed a call and its
> override was lost (`Card(buttonLabel: "Buy")` drew the nested copy's own "Add"). Each emitter now leaves out a
> forward into an instance its body inlines: SwiftUI draws each forwarding body on trial
> (`SwiftUIComponentScope.dropRefusedForwards`), React judges the instance as its body would
> (`ReactEmitter.drawsInline`). An instance overriding the prop is then inlined. The same review found that the
> forward's node was read as the inner component holds it. A nested instance's own paint over a node that paints
> nothing defaulted to clear. `PropForward.leaf` is now the node as the instances along the path draw it. The lint
> now judges a forwarded ID-path key field by field, as SwiftUI does. Tests: `ForwardingPropsEdgeCaseTests`,
> `ForwardingPropsLintEdgeCaseTests`.

- No-op judgment applies only where `InstanceOverrides` is given the document's components (SwiftUI does; React's
  key-level `hasUnmapped` is unchanged and still inlines any key no prop names, as for direct descendants).
- The lint reports an ID-path key that changes a nested node no prop forwards to (new: before, such keys were
  never reported), only for definitions that declare `codegen.props`.

### Measured

The brief's command, `.build/debug/woodcase generate swiftui Tests/WoodcaseTests/Fixtures/woodcase-app.pen --output
<dir> --name WoodcaseApp`, then `grep -r "woodcase: inlined from" <dir>/Sources | wc -l`: **0 before and 0 after.**
The fixture's screen instances are top-level `ref`s, which the page analyzer does not emit, so that command cannot
see them. The effect is measured at the model level instead: a temporary test (not kept) looped over every `ref`
of `woodcase-app.pen` with an ID-path key and built `InstanceOverrides` against its analyzed component, without
and with `nested: NestedComponents(document:)`. Of 41 refs, 14 have ID-path keys (270 keys; x 106, y 192, width 98,
height 84): **14 unmapped before, 2 after**. Reproduce by restoring such a probe in `Tests/WoodcaseTests`;
`swift test --filter <probe>`.
