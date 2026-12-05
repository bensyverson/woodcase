//
//  PropertyColumnRefusal.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// Refuses a `--props` path no node type defines, before `tree` or `find` prints a row.
///
/// A column of dashes under `kind.contnet` reads as an answer — "no node has content" —
/// when the question was misspelled, and `find` turns the same typo into "no matches".
/// A path some type defines but no row in the listing carries is a legitimate empty
/// column, and keeps its dash and ``PropertyColumnWarning``'s hint; only a path that no
/// node of any type could carry is refused.
enum PropertyColumnRefusal {
    /// Throws for the first requested path no node type defines and no row carries.
    ///
    /// A row that does carry the path settles it: a node of a type Woodcase has no
    /// schema for keeps its own `kind.*` keys, and those are real columns.
    ///
    /// - Parameters:
    ///   - properties: The property paths that were asked for.
    ///   - rows: Every row the walk produced.
    /// - Throws: ``CommandFailure`` with ``ExitCode/usage``, leading with the near path
    ///   when there is one.
    static func refuseUndefinedPaths(_ properties: [String], in rows: [TreeRow]) throws {
        for path in properties where !NodePropertyCodec.isDefinedPath(path) {
            guard !rows.contains(where: { $0.properties?[path] != nil }) else { continue }
            let near = NearMiss.nearestPaths(to: path, among: Array(NodePropertyCodec.definedPaths))
            let lead = near.isEmpty
                ? "--props: no node type has \"\(path)\"."
                : "--props: no node type has \"\(path)\"; did you mean "
                + near.map { "`\($0)`" }.joined(separator: " or ") + "?"
            throw CommandFailure(
                message: lead + " Property paths are prefixed — \"common.name\", \"kind.content\", "
                    + "\"kind.fills\"; `woodcase schema <type>` lists a type's paths.",
                exitCode: .usage
            )
        }
    }
}
