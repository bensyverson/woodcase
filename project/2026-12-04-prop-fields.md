# Props that carry icons, root fills, recolored text and instance-typed images

2026-12-04, leaf `7u1UeS` (follows cause 3 of [SwiftUI instance calls](2026-09-28-swiftui-instance-calls.md)).
A `codegen.props` entry named a node, and the node's first offer was the prop: a text's content, a shape's paint.
That left four overrides of `woodcase-app` with no prop to carry them. This note records what a prop can now name
and the decisions behind it.

## What a prop can name

- **An icon's glyph.** `PropType.icon`; the override is `icon` (or an older icon_font node's `iconFontName`),
  `PropMapper.Value.icon(name)`. SwiftUI declares it as the `PenIconShape` that draws the glyph
  (`icon: PenIconShape = PenIconShape(file: "lucide.ttf", glyph: 0xE176)`), now `public`; an instance passes the
  glyph resolved at generation time, in the *component's* icon library and weight (an instance names only the glyph;
  an override of `library` stays unmapped and inlines).
- **The component's root.** An empty path names the root. The prop reads the instance's own properties
  (`ref.fill`): `PropMapper.map(overrides:rootOverrides:to:)` files them under the root's id.
- **A second field of one node: `Path@field`.** `@content`, `@fill`, `@icon` (`PropPath`). A node named like a
  selector wins over the selector, so existing files keep their meaning.
- **A color on a node that draws no paint** (a status bar's page fill; an empty frame): a prop on a paintless
  fills-capable node is a `Color?`, drawn clear until a caller passes one.
- **An image typed by the instances.** If any instance gives the target an image fill, a color-typed prop becomes
  `imageURL` with no default (`ComponentAnalyzer.typeImageProps`). SwiftUI draws the `Image?` over the node's own
  color when passed; React lays `backgroundImage` over the component's own paint.

## Decisions

1. **A text prop whose instances recolor the text: a second prop on the same node, not a color carried beside the
   content.** The mechanism already existed (one node, several props, one per field; `propsByNodeID` is one-to-many),
   so a call site reads `Row(score: "Med", scoreTint: .muted)`, a prop stays one field of one node, and no compound
   `Value` is needed. Carrying the color beside the content would make a prop two fields, and the question "what is
   the default of a prop that is a text and a color" would have no single answer. An icon's color is carried the
   same way. What was missing was a way to *declare* the second prop: the type was inferred from the node alone, so
   two props on a text node were both strings. `@fill` is that declaration.
2. **The selector is a path suffix (`Trailing/Score@fill`), not a new object form of `codegen.props`.** It keeps the
   declaration a string map that the editing verbs, the lint and the CLI already read and write.
3. **React declines the new props** (`ReactEmitter.readableComponents`): icon props, `@field` props and root
   props are not declared. React's bodies read a text's content and a frame's image only (a color prop is declared
   there and never read, a gap this change does not widen), and a prop left in would count as carrying an override
   it drops, where left out the instance is inlined. React's instance of a root fill already keeps its `style`.
   Follow-up: an icon prop in React needs a name-to-component map; a color prop needs a body that reads it.
4. **An image over a color is placed cover-sized, as an image fill with no mode is.** The instances' mode is not carried.
5. **The instance-typed image is codegen's reading only.** `inferPropType(from:field:)` (the editing verbs and the
   lint) still reports the node's own paint, since it sees no instances.

## Measured

`woodcase generate swiftui Tests/WoodcaseTests/Fixtures/woodcase-app.pen --output <dir> --name WoodcaseApp`, then
`grep -r "woodcase: inlined from" <dir>/Sources | wc -l`: 10 before, 4 after. The fixture's components gained
`codegen.props` for them (`PencilListItem`: `icon`, `iconTint`, `scoreTint`; `ActionButton` and `StatusBar`:
`background`, the root). The 4 left are the wish list's `wi1`..`wi4`: their thumbnail is 52 by 52 with a corner radius
of 10 where the component's is 44 by 44 and 8, which no prop carries. Whether a prop may carry a node's size and
corner radius, or such a state is a designer-drawn variant of the component, is a question about what a prop is,
left for Ben (leaf note on `7u1UeS`).
