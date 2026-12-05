//
//  PenMigrationException.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A way Woodcase's migration is allowed to differ from Pen's save, and why.
struct PenMigrationException: Friendly, CustomTestStringConvertible {
    /// The fixtures it covers; empty covers every fixture.
    var fixtures: [String] = []

    /// A regular expression the whole difference line must match.
    var pattern: String

    /// Why Woodcase differs.
    var reason: String

    var testDescription: String {
        reason
    }

    func covers(_ fixture: String, _ difference: String) -> Bool {
        guard fixtures.isEmpty || fixtures.contains(fixture),
              let regex = try? Regex(pattern)
        else { return false }
        return (try? regex.wholeMatch(in: difference)) != nil
    }

    static let all: [PenMigrationException] = [
        PenMigrationException(
            pattern: #"only here: .*[^ ]+ connection"#,
            reason: "Pen deletes a connection; Woodcase keeps it, and a file it writes stores it as a path Pen keeps"
        ),
        PenMigrationException(
            fixtures: tintFixtures,
            pattern: ##"color at .* note: "#[0-9A-F]{6}" here, nothing in Pen"##,
            reason: "Woodcase moves metadata.woodcase.tint, or a post-it's bare tint, to the note's color; Pen adds none"
        ),
        PenMigrationException(
            fixtures: tintFixtures,
            pattern: ##"tint at .* note: nothing here, "#[0-9A-F]{6}" in Pen"##,
            reason: "The tint Woodcase moved to the color leaves the metadata; Pen keeps it there"
        ),
        PenMigrationException(
            fixtures: ["notes-comments-prompts.pen", "postits.pen"],
            pattern: #"content at .* note: "" here, nothing in Pen"#,
            reason: "Woodcase writes a note's empty content back as the file wrote it; Pen leaves it out"
        ),
        PenMigrationException(
            fixtures: idlessFixtures,
            pattern: #"only here: .* > @[^ ]+ > None [a-z]+"#,
            reason: "A node written in an override without an id stays without one; Pen gives it a random id"
        ),
        PenMigrationException(
            fixtures: idlessFixtures,
            pattern: #"only in Pen: .* > @[^ ]+ > [A-Za-z0-9]{5} [a-z]+"#,
            reason: "Pen's random id for a node an override wrote without one"
        ),
        PenMigrationException(
            fixtures: ["lint/override-target-not-found.pen"],
            pattern: #"only here: .* > @NoSuch"#,
            reason: "Pen drops an override of a node that does not exist; Woodcase keeps it, and lint names it"
        ),
        PenMigrationException(
            fixtures: ["lint/override-value-rejected.pen"],
            pattern: #"content at .* > @Lbl01: \{"a":1\} here, "" in Pen"#,
            reason: "Pen empties an override value of the wrong shape; Woodcase keeps it, and lint names it"
        ),
        PenMigrationException(
            fixtures: ["parser-all-node-types.pen", "v2.9/parser-all-node-types.pen"],
            pattern: #"only (here: ref1 ref|in Pen: ref1 frame)"#,
            reason: "Pen turns a ref to a node that is not reusable into a copy of it; Woodcase keeps the ref"
        ),
        PenMigrationException(
            fixtures: ["loops/looped.pen", "parser-unknown-properties.pen", "preserved-extras.pen"],
            pattern: "Pen cannot read it",
            reason: "Pen refuses to open component loops and unknown node types; Woodcase reads and keeps them"
        ),
        PenMigrationException(
            fixtures: ["pages-malformed.pen"],
            pattern: #"only here: (Dup01|Cmp01)-2 [a-z]+"#,
            reason: "Woodcase renames a repeated id with a number, the same on every read; Pen picks it at random"
        ),
        PenMigrationException(
            fixtures: ["pages-malformed.pen"],
            pattern: #"only in Pen: [A-Za-z0-9]{5} [a-z]+"#,
            reason: "Pen's random id for a repeated one"
        ),
        PenMigrationException(
            fixtures: ["pages-malformed.pen"],
            pattern: #"page ids: \["Pg001-2", "Pg002", "Nst01"\] here, \["[A-Za-z0-9]+", "Pg002", "Nst01"\] in Pen"#,
            reason: "A page sharing an id with a node is renamed: numbered here, at random in Pen"
        ),
    ]

    /// The fixtures whose notes still keep their color in metadata.
    private static let tintFixtures = [
        "metadata-old-style.pen", "migrate-2.22.pen", "migrate-2.25.pen", "notes-comments-prompts.pen", "postits.pen",
    ]

    /// The fixtures that write a node into an override without giving it an id.
    private static let idlessFixtures = [
        "instances-fills.pen", "lint/override-value-rejected.pen", "slot-override-keys.pen",
    ]
}
