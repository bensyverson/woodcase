<!-- agents:begin review@a29ac4 -->
# Code review

Independent review catches bugs that green tests miss. It covers code meant to be kept. A prototype declared up front — a `spike` label on its container, or a ruling in the `AGENTS.md` head — is exempt until it is built on or merged, and then all of it counts as unreviewed.

## When

Review the unreviewed work at the first of:

- **A job container closes.**
- **About 1,500 lines of production code** across the unreviewed leaves' commits, not counting tests, goldens, vendored or generated code.
- **A commit touches a persisted or wire format, `unsafe` or FFI code, locking, or deletion.** Review it before building on it.
- **Handoff.** Review what's left, or name the unreviewed commit range in the handoff for the next session to review first.

The unreviewed work is every closed leaf since the baseline without the `reviewed` label:

```sh
job ls --status done --leaves --without-label reviewed --since <baseline>
```

The baseline is a `Review baseline: <RFC3339 time>` line in the head of `AGENTS.md`. If there is none, add one with the current time; work closed before it is out of scope.

## How

- **One fresh reviewer per surface**, briefed as below, never given the author's report.
- **A finding counts once confirmed** by a probe that reproduces it or a trace with file and line.
- **File each confirmed finding the reviewer didn't fix as a leaf** carrying its reproduction, with `--found-in` naming the reviewed leaf.
- **Dispatch the fix if you can.** Unless you're past your limit, dispatch the fix immediately, so issues don't pile up.

## Briefing the reviewer

- **The code, by commit**, and where it lives. Not the author's account of it: a reviewer handed the reasoning tends to confirm it.
- **The goal as what must never happen, then the criteria.** The criteria say what the author tested, and the goal says what to try to break. A finding outside every criterion is the one the author couldn't see.
- **The stakes in both directions.** Name what the change could do wrongly and what it could fail to do. Fail-closed code has both: a wrong action, and a guard that never lets go.
- **The domain docs** that say how the system should behave, so the reviewer reasons about the system and not just the diff.
- **The failure classes this change invites**, chosen for it: races, error paths that fall through to a decision, tests that pass for the wrong reason, docs that claim more than the code does, plus the project's own traps.
- **The bar:** confirm each finding with a probe test it writes and runs, or a trace with file and line; mark anything else SUSPECTED, and keep the probe, because it becomes the fix's red test.
- **The quick-fix allowance** (Fixes, below), and the worktree it fixes in.
- **The report's shape:** each finding with severity and reproduction, marked *fixed* or *to file*, then what was checked and found sound, so its coverage is visible. Say plainly that "nothing serious" is an acceptable answer, which takes away the pull to manufacture findings.

## Fixes

- **The reviewer finishes the review before it fixes anything.** Every finding is confirmed and written down first. A reviewer that fixes as it goes starts reading as an author, and the rest of its review stops being independent.
- **Then it fixes a confirmed finding on the spot when filing it would cost more than fixing it**: the fix is quick, it stays inside code the reviewed commits added or changed, and it needs no decision. It fixes red/green on its own branch, with its probe as the red test, seen failing before the fix and passing after, and reports the finding as fixed, with its reproduction. A quick fix needs no leaf.
- **Everything else goes back to be filed**: a fix that would take a real share of a session, that needs a decision, that sits in another agent's files, or that changes behavior older than the reviewed commits. A one-line change to old behavior is still a change to old behavior. The reviewer reports it with its reproduction and leaves the code alone.
- **The report names its riskiest fix and says why.** "Quick" is the reviewer's judgment call, and this shows where it was stretched.
- **A reviewer's probes and fixes are its deliverable.** Integrate them as you would a builder's branch (`delegation.md` ▸ Workflow, step 7) before the review counts as integrated. The integrator's read of the diff is a quick fix's review; a fix in fail-closed code is also run against its reproduction by a fresh verifier, because over-blocking doesn't show in a diff. A red probe for a filed finding lands ignored, with its leaf named (the repo's convention for a red probe), so it stays that fix's red test. When a probe is meant for a fixer, the integrator copies it into the fixer's worktree; never point an agent at where it lies.
- **The author fixes the filed findings** while it is still running with room in its context. Otherwise a fresh agent does, assigned by file ownership (`delegation.md`), briefed with the finding and its reproduction.
- **Verify each fix against the reproduction**, by the reviewer or a fresh verifier.

## Mark it

```sh
job label add <id> [<id>...] with reviewed
```
<!-- agents:end review -->
