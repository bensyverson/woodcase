//
//  ActivityRowFormatter.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// Renders activity events as the one-row-per-event listing `woodcase activity` and
/// `woodcase undo` print.
///
/// A header row, then six cells per event: the time in the log's own UTC wire form (so
/// a row and its log line read the same, date included), the writer's identity, the
/// verb, how many nodes the event touched, and the first of them by name path and by
/// id — the address last, as every row listing has it. Cells follow
/// ``Woodcase/RowCell``'s rule: a path with a space is JSON-quoted, and `-` stands for
/// what is absent — the path and id of an event that touched no node (a variable, an
/// import, a theme axis), or the identity of an unattributed one.
///
/// ```text
/// time  who  op  nodes  path  id
/// 2026-08-29T16:31:04.120Z  ana  set  1  layout-vertical/first  Fst01
/// 2026-08-29T16:31:05.004Z  ana  theme  0  -  -
/// ```
///
/// The cells are joined by two spaces and not padded: `--follow` prints a row the
/// moment it is logged, before the rows that would decide a column's width exist.
///
/// This is the human-readable form only. `--json` bypasses it entirely and prints each
/// ``ActivityEvent``'s own wire form instead — see `Activity`.
enum ActivityRowFormatter {
    /// The width of the longest ``ActivityEvent/Kind`` raw value, which `changes` pads
    /// its verb column to.
    static let verbColumnWidth = ActivityEvent.Kind.allCases.map(\.rawValue.count).max() ?? 0

    /// The header row, printed once above the rows.
    static let header = AlignedTable.text([["time", "who", "op", "nodes", "path", "id"]], aligned: false)

    /// Renders one event as a row.
    ///
    /// - Parameter event: The event to render.
    /// - Returns: The row, with no trailing newline.
    static func row(for event: ActivityEvent) -> String {
        AlignedTable.text([cells(for: event)], aligned: false)
    }

    /// Renders events as the header and one row each, in the order given.
    ///
    /// - Parameter events: The events to render. The caller orders them — oldest first
    ///   to read as a feed, newest first for what an undo reversed.
    /// - Returns: The lines joined by newlines, with no trailing newline. Empty for an
    ///   empty list: no header over nothing.
    static func text(_ events: [ActivityEvent]) -> String {
        guard !events.isEmpty else { return "" }
        return ([header] + events.map(row)).joined(separator: "\n")
    }

    /// One event's cells, in column order.
    ///
    /// - Parameter event: The event.
    /// - Returns: Time, identity, verb, node count, first path, first id.
    static func cells(for event: ActivityEvent) -> [String] {
        cells(
            time: ActivityEvent.wireTime(event.time),
            identity: event.identity,
            op: event.op.rawValue,
            nodes: event.nodes,
            paths: event.paths
        )
    }

    /// One row's cells from an event's parts, for a report that keeps the parts rather
    /// than the event (`undo`'s).
    ///
    /// - Parameters:
    ///   - time: The time, in the log's wire form.
    ///   - identity: The writer, or ``Woodcase/ActivityEvent/unattributed``.
    ///   - op: The verb.
    ///   - nodes: The node ids touched, most specific first.
    ///   - paths: Their name paths, in the same order.
    /// - Returns: Time, identity, verb, node count, first path, first id.
    static func cells(time: String, identity: String, op: String, nodes: [String], paths: [String]) -> [String] {
        [
            time,
            RowCell.text(identity == ActivityEvent.unattributed ? nil : identity),
            op,
            String(max(nodes.count, paths.count)),
            RowCell.text(paths.first),
            RowCell.text(nodes.first),
        ]
    }
}
