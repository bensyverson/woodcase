# The full suite caps how many tests run at once

2026-12-05, issue `qF2apE`. Author: Claude (Sonnet 5.5), for Ben. Measured on `grace` (8 cores, 2x display).

## Symptom

`scripts/release 0.2.0` stopped at its check twice on this host: file watcher, follow and lock tests
outlasted deadlines of 10 to 120 s. They pass alone.

## Cause

Swift Testing starts every test of a target at once. The samples taken during the stall show all eight
cooperative threads in CPU-bound tests (codegen parity, PNG encoding, render comparisons, the property
oracle). A test that suspends has to queue behind that backlog to resume. In the sampled run the watcher,
follow and lock tests started at 20:42:51 and came back together at about 20:45:20.
Nothing was deadlocked.

## Fix

`scripts/test` sets `SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH` to twice the cores. The release
check runs it.

| `WoodcaseTests` alone (`scripts/sample-suite <dir>`) | wall clock | failures beyond the 4 known issues |
| --- | --- | --- |
| uncapped | 403 s | 15, all watcher, follow or lock |
| capped at 16 | 376 s | 1, the order-dependent font test below |

One run of each, so this is not a soak.

The one failure under the cap was `PenFontCatalogTests` "A variable family lists every hundred its weight
axis spans": the font registry is process-wide, and it saw Inter italics another test had registered. It
now compares upright faces only.

## Passed over

- **Longer deadlines.** The wait is the length of the backlog, which grows with the suite.
- **A separate run or target for the timing suites.** More to maintain, and the next test with a deadline
  has to know to move there.

The variable is experimental. If a toolchain renames it the cap silently goes away and these failures
come back; check it first.
