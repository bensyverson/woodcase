//
//  PropertyColumnWarning.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// Says on standard error that a `--props` column came back empty on every row.
///
/// A path no node type defines — a typo, or an unprefixed `content` — never gets here:
/// ``PropertyColumnRefusal`` refuses it first. What is left is a real property that no
/// row in this listing carries, which is a legitimate empty column, so the rows are
/// unaffected — stdout stays parseable and the exit code is whatever the verb decided —
/// and this sentence only says why the column is empty.
enum PropertyColumnWarning {
    /// Writes one line per requested path that no row carries.
    ///
    /// The default columns say nothing: a caller who wrote a bare `--props` named no path,
    /// so an empty one among them is the verb's choice rather than their typo.
    ///
    /// When every row in the listing is a component instance and the walk did not expand
    /// them, an empty column is not a typo either — it is the property grammar working as
    /// designed against rows whose children, where the property most likely lives, were
    /// never read. `tree <ref> --props kind.content` on a bare instance reads exactly this
    /// way, so the sentence adds `--expand` rather than leaving the reader to restate the
    /// same guess a second time.
    ///
    /// - Parameters:
    ///   - properties: The property paths that were asked for.
    ///   - rows: The rows the columns were read onto — every row the walk produced, not
    ///     only the ones a verb went on to print.
    ///   - expand: Whether the walk expanded component instances. `false` is what lets an
    ///     unexpanded ref's empty column earn the `--expand` remedy.
    static func warnAboutEmptyColumns(_ properties: [String], in rows: [TreeRow], expand: Bool) {
        guard properties != Tree.defaultPropertyPaths else { return }
        let onlyUnexpandedInstances = !expand && !rows.isEmpty && rows.allSatisfy(\.isInstance)
        for path in properties where !rows.contains(where: { $0.properties?[path] != nil }) {
            var message = "--props: no node in this listing has \"\(path)\". Property paths are prefixed — "
                + "\"common.name\", \"kind.content\", \"kind.fills\"."
            if onlyUnexpandedInstances {
                message += " Every row here is a component instance with its children left out of the "
                    + "listing — pass --expand to walk into them and read their properties."
            }
            StandardError.write(message)
        }
    }
}
