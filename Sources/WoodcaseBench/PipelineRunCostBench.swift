//
//  PipelineRunCostBench.swift
//  WoodcaseBench
//

import Foundation
import Woodcase

/// What Woodcase costs one of Penumbra's edit pipeline runs for a one-node insert or
/// delete on its 2,464-node perf board — the burst `scripts/probes/insert-burst.json`
/// plays, which inserts a rectangle into an artboard and deletes it, alternating two of
/// the eight artboards.
///
/// Each step times the three Woodcase pieces of a run (leaves `ZbYmcX`, `vPzUsY`):
///
/// - `snapshot`: ``EditableDocument/materializeSnapshot(overlaying:isolation:)``;
/// - `compare`: comparing each top-level node with the last snapshot's, as Penumbra's
///   incremental expansion does to find the boards to expand again;
/// - `layout`: ``PenLayoutState/update(to:invalidation:)`` with the document's
///   ``EditableDocument/layoutInvalidation``, which keeps the ``PenLayoutIndex`` too.
///
/// Beside each, it times what the piece cost before those leaves, in the same binary:
/// ``EditableDocument/materialize()``, which builds every tree afresh as a snapshot did;
/// comparing two such builds, which walks every unchanged board; and
/// ``PenLayoutIndex/init(_:)``, which every structural edit's layout update used to run.
///
/// The board holds no refs and no variables, so the snapshot is what expansion and
/// resolution would hand layout. It needs the board; write it with Penumbra's
/// `scripts/perf-board <dir>`.
enum PipelineRunCostBench {
    /// The bench.
    static let bench = Bench(
        name: "pipeline-run-cost",
        summary: "Snapshot, root comparison and layout for one-node inserts on Penumbra's perf board",
        arguments: "<perf-large.pen>",
        run: { arguments in
            guard let path = arguments.first else {
                throw Bench.UsageError(
                    description: "usage: WoodcaseBench pipeline-run-cost <perf-large.pen> (Penumbra scripts/perf-board writes it)"
                )
            }
            try await run(board: URL(fileURLWithPath: path))
        }
    )

    /// The artboards the burst inserts into, in turn.
    private static let artboards = ["artboard-00308", "artboard-00616"]

    /// The median and p95 of some samples, formatted.
    private static func summary(_ samples: [Duration]) -> String {
        let sorted = samples.sorted()
        return String(
            format: "median %.3f ms p95 %.3f ms",
            BenchClock.milliseconds(sorted[sorted.count / 2]), BenchClock.milliseconds(sorted[sorted.count * 95 / 100])
        )
    }

    @MainActor
    private static func run(board url: URL) async throws {
        let document = try EditableDocument(from: PenParser.parse(contentsOf: url))
        document.primeLayoutCache(with: [:])
        document.clearDirtyNodes()
        var last = await document.materializeSnapshot()
        var state = PenLayoutState(document: last)
        print("PROBE nodes \(state.index.count) boards \(last.firstPageChildren.count)")

        let clock = ContinuousClock()
        var snapshotTimes: [Duration] = []
        var compareTimes: [Duration] = []
        var layoutTimes: [Duration] = []
        var indexed: [Int] = []
        var rebuildTimes: [Duration] = []
        var deepCompareTimes: [Duration] = []
        var fullIndexTimes: [Duration] = []
        var lastFresh = document.materialize()
        for step in 0 ..< 400 {
            let id = "bench-insert-\(step / 2)"
            if step.isMultiple(of: 2) {
                let node = PenNode(
                    id: id,
                    common: PenNodeCommon(x: .literal(60), y: .literal(930)),
                    kind: .rectangle(PenNode.RectangleData(width: .fixed(160), height: .fixed(48)))
                )
                try document.apply(.insertNode(EditOperation.InsertNode(node: node, parentID: artboards[step / 2 % 2], pageID: nil)))
            } else {
                try document.apply(.deleteNode(EditOperation.DeleteNode(nodeID: id)))
            }
            let invalidation = document.layoutInvalidation
            document.clearDirtyNodes()

            var snapshot = last
            await snapshotTimes.append(clock.measure {
                snapshot = await document.materializeSnapshot()
            })
            var changed = 0
            compareTimes.append(clock.measure {
                changed = zip(snapshot.firstPageChildren, last.firstPageChildren).count(where: { $0 != $1 })
            })
            guard changed == 1 else {
                throw Bench.UsageError(description: "step \(step) changed \(changed) boards, not one")
            }
            var change = PenLayoutChange()
            layoutTimes.append(clock.measure {
                change = state.update(to: snapshot, invalidation: invalidation)
            })
            indexed.append(change.stats.nodesIndexed)
            last = snapshot

            var fresh = lastFresh
            rebuildTimes.append(clock.measure { fresh = document.materialize() })
            deepCompareTimes.append(clock.measure {
                changed = zip(fresh.firstPageChildren, lastFresh.firstPageChildren).count(where: { $0 != $1 })
            })
            fullIndexTimes.append(clock.measure { _ = PenLayoutIndex(snapshot) })
            lastFresh = fresh
        }
        let warm = 20
        print("PROBE snapshot \(summary(Array(snapshotTimes.dropFirst(warm))))")
        print("PROBE compare \(summary(Array(compareTimes.dropFirst(warm))))")
        print("PROBE layout \(summary(Array(layoutTimes.dropFirst(warm))))")
        let sortedIndexed = indexed.sorted()
        print("PROBE nodes indexed per run median \(sortedIndexed[sortedIndexed.count / 2]) max \(sortedIndexed.last ?? 0)")
        print("PROBE before: full rebuild \(summary(Array(rebuildTimes.dropFirst(warm))))")
        print("PROBE before: deep compare \(summary(Array(deepCompareTimes.dropFirst(warm))))")
        print("PROBE before: full index \(summary(Array(fullIndexTimes.dropFirst(warm))))")
    }
}
