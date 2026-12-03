//
//  PenMigrationManifestTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Woodcase's migration of every fixture, held against the committed record of Pen
/// 0.3.22's save of it. Pen itself is never run here.
struct PenMigrationManifestTests {
    private static let manifest = try? PenMigrationManifest.load()

    private static var names: [String] {
        manifest?.fixtures.keys.sorted() ?? []
    }

    @Test("The manifest was written by the pen CLI this model follows")
    func written() throws {
        let manifest = try PenMigrationManifest.load()
        #expect(manifest.pen == "0.3.22")
        #expect(manifest.fixtures.count > 200)
    }

    /// Every fixture's differences, worked out once. A fixture that is missing or cannot
    /// be compared says so as its difference.
    private static let found: [String: [String]] = (manifest?.fixtures ?? [:]).reduce(into: [:]) { result, entry in
        do {
            result[entry.key] = try differences(name: entry.key, pen: entry.value)
        } catch {
            result[entry.key] = ["cannot compare: \(type(of: error))"]
        }
    }

    @Test("Migrating a fixture differs from Pen's save only in listed ways", arguments: names)
    func matches(name: String) throws {
        let differences = try #require(Self.found[name])
        let unlisted = differences.filter { difference in
            !PenMigrationException.all.contains { $0.covers(name, difference) }
        }
        #expect(unlisted.isEmpty, "\(unlisted.prefix(12).joined(separator: "\n"))")
    }

    @Test("Every listed exception is still seen", arguments: PenMigrationException.all)
    func seen(exception: PenMigrationException) {
        let seen = Self.found.contains { name, differences in
            differences.contains { exception.covers(name, $0) }
        }
        #expect(seen, "no fixture differs this way any more: \(exception.reason)")
    }

    private static func differences(name: String, pen: PenMigrationManifest.Fixture) throws -> [String] {
        let data = try Data(contentsOf: PenMigrationManifest.folder.appending(path: name))
        let document: PenDocument
        do {
            document = try PenParser.parse(data)
        } catch {
            return pen.failed == nil ? ["Woodcase cannot read it"] : []
        }
        guard let pages = pen.pages else { return ["Pen cannot read it"] }
        let ours = try PenMigrationRecord(saving: document).pages
        var result: [String] = []
        if ours.map(\.id) != pages.map(\.id) {
            result.append("page ids: \(ours.map { $0.id ?? "-" }) here, \(pages.map { $0.id ?? "-" }) in Pen")
        }
        if ours.map(\.name) != pages.map(\.name) {
            result.append("page names: \(ours.map { $0.name ?? "-" }) here, \(pages.map { $0.name ?? "-" }) in Pen")
        }
        for (mine, theirs) in zip(ours, pages) {
            let record = try PenMigrationRecord.page(id: theirs.id, name: theirs.name, lines: theirs.nodes)
            result += differences(mine.entries, record.entries)
        }
        return result
    }

    /// One line per node or override only one side has, and per property they differ on.
    private static func differences(
        _ ours: [PenMigrationRecord.Entry], _ pen: [PenMigrationRecord.Entry]
    ) -> [String] {
        let mine = Dictionary(ours.map { ($0.path, $0.properties) }) { first, _ in first }
        let theirs = Dictionary(pen.map { ($0.path, $0.properties) }) { first, _ in first }
        var result: [String] = []
        for entry in ours where theirs[entry.path] == nil {
            result.append("only here: \(entry.path)")
        }
        for entry in pen {
            guard let properties = mine[entry.path] else {
                result.append("only in Pen: \(entry.path)")
                continue
            }
            for key in Set(properties.keys).union(entry.properties.keys).sorted()
                where properties[key] != entry.properties[key]
            {
                result.append(
                    "\(key) at \(entry.path): \(spell(properties[key])) here, \(spell(entry.properties[key])) in Pen"
                )
            }
        }
        let shared = ours.map(\.path).filter { theirs[$0] != nil }
        if shared != pen.map(\.path).filter({ mine[$0] != nil }) {
            result.append("order differs")
        }
        return result
    }

    private static func spell(_ value: AnyCodable?) -> String {
        value.map { PenPostIt.json($0) } ?? "nothing"
    }
}
