# One revision vocabulary: a proposal (2026-12-05)

Author: Claude, for Ben. Leaf `fVgF7s` (audit F6, [the CLI agent audit](2026-10-10-cli-agent-audit.md)). The leaf
asks for a proposal before anyone builds it. **Status: agreed by Ben, 2026-12-05.**

## The problem

There are two revisions:

- the **node revision**, which `--rev` checks;
- the **document revision**, which changes on any write.

Since `510d831`, `--rev` also accepts the current document revision and prints a hint. Today the CLI names them five
ways:

- **Text, reads:** `tree` and `find` print `rev X  N rows`, and that `rev` is the *document's*.
- **Text, writes:** `set`, `add`, `cp`, `mv` and `override` print `rev X` (the node) and `document X`.
- **Text, other verbs:**
  - `vars`, `imports` and `undo` print `revision X`;
  - `apply` prints `— revision X`;
  - `lint`, `themes`, and the text output of `vars` and `imports` print no revision at all.
- **JSON:**
  - `revision` means the document in `tree`, `vars`, `imports` and `undo`, but the node in `get`;
  - `set`, `add`, `apply` and js say `documentRevision` and `nodeRevision`.

So an agent cannot tell from the word which token it holds. That is exactly the confusion F1 hit.

## Proposal

- **Text labels by scope:**
  - `rev` always means a node revision, the token `--rev` wants;
  - `docrev` always means the document revision.
  - The bare word `revision` goes away.
- **One JSON key per meaning:** `nodeRevision` and `documentRevision`, everywhere. Today's `revision` key retires,
  including in `get`, where it means the node.
- **Every read prints `docrev`:** `get`, `tree`, `find`, `lint`, `vars`, `imports`, `themes` and `activity`, on their
  header line.
- **Every write prints both:** `rev` for each node it touched, and the new `docrev`, as writes do today under the new
  label.
- **`tree`'s header changes** from `rev X  N rows` to `docrev X  N rows`. A per-row `rev` column stays node-scoped.

## Options passed over

- **`rev` and `document`**, as writes print today. These are shorter, but `document X` reads like a file name next to
  paths.
- **`node-rev` and `doc-rev`.** These are symmetric and the plainest, but they cost more tokens on every row of a
  text listing, and `rev` is already what the flag is called.
- **`revision` for the document and `rev` for the node.** This depends on telling two forms of one word apart, which
  is today's trap.

## What Ben decides

- Whether to use `rev`/`docrev` for text, with `nodeRevision`/`documentRevision` for JSON, or one of the options
  passed over.
- That this breaks the text and JSON shapes of every verb listed above. The project is at the build stage, so the
  plan is no compatibility shims.

Once decided, this builds as one leaf after `3HsmAU`, the row shape, because both rewrite the same headers.
