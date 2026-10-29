//
//  GetInstancesFillTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// `woodcase get <definition> --instances` lists the instances a stored ref's overrides
/// write too — in a slot fill, or as a `descendants` entry replacing a node — by
/// expanded address, each marked with how it is written, so an agent knows a write to
/// it is an override on the ref.
@Suite("woodcase get --instances, fills and replacements")
struct GetInstancesFillTests {
    /// The instances in `instances-fills.pen`, in the order the listing gives them: each
    /// written one where the ref that writes it sits.
    private static let ids = ["Zta01", "Hld01/Fil01", "Swp01/Pin01", "Alp01"]

    @MainActor
    @Test("Fill and replacement instances are listed by expanded address, where their ref sits")
    func listsWrittenInstances() throws {
        let fixture = try CommandFixture(fixture: "instances-fills.pen")
        let run = try fixture.run("get", fixture.file.path, "Chip", "--instances")

        #expect(run.status == 0)
        #expect(run.stdoutLines[0].hasSuffix("4 instances"))
        let rows = Array(run.stdoutLines.dropFirst())
        let ids: [String] = rows.map { (row: String) -> String in
            String(row.split(separator: " ", omittingEmptySubsequences: true)[1])
        }
        #expect(ids == Self.ids)
    }

    @MainActor
    @Test("A written instance's row carries its ref's revision and says how it is written")
    func textMarksPlacement() throws {
        let fixture = try CommandFixture(fixture: "instances-fills.pen")
        let run = try fixture.run("get", fixture.file.path, "Chip", "--instances")
        let holder = try Self.revision(of: "Hld01", in: fixture)
        let swapper = try Self.revision(of: "Swp01", in: fixture)

        let rows = Array(run.stdoutLines.dropFirst())
        try #require(rows.count == 4)
        #expect(rows[1].hasPrefix("Board/Holder/Body/Filled"))
        #expect(rows[1].hasSuffix("Hld01/Fil01  rev \(holder)  fill"))
        #expect(rows[2].hasPrefix("Board/Swapper/#Pin01"))
        #expect(rows[2].hasSuffix("Swp01/Pin01  rev \(swapper)  replacement"))
        #expect(!rows[0].hasSuffix("fill") && !rows[3].hasSuffix("fill"), "a stored instance carries no marker")
    }

    @MainActor
    @Test("--json carries each written instance's address, its ref's revision and its placement")
    func jsonCarriesPlacement() throws {
        let fixture = try CommandFixture(fixture: "instances-fills.pen")
        let run = try fixture.run("get", fixture.file.path, "Chip", "--instances", "--json")

        #expect(run.status == 0)
        let report = try JSONDecoder().decode(InstanceReport.self, from: Data(run.stdout.utf8))
        #expect(report.instances.map(\.id) == Self.ids)
        #expect(report.instances.map(\.placement) == [.stored, .fill, .replacement, .stored])
        #expect(report.instances.map(\.address) == [
            "Board/Zeta", "Board/Holder/Body/Filled", "Board/Swapper/#Pin01", "Board/Alpha",
        ])
        #expect(try report.instances[1].rev == (Self.revision(of: "Hld01", in: fixture)))
        #expect(report.definition.placement == .stored)
    }

    @MainActor
    @Test("A fill instance's row is one get reads back: its id, name path and revision")
    func fillRowResolves() throws {
        let fixture = try CommandFixture(fixture: "instances-fills.pen")
        let listing = try fixture.run("get", fixture.file.path, "Chip", "--instances", "--json")
        let report = try JSONDecoder().decode(InstanceReport.self, from: Data(listing.stdout.utf8))
        let fill = try #require(report.instances.first { $0.placement == .fill })

        let run = try fixture.run("get", fixture.file.path, fill.id)
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdoutLines.first == "\(fill.id)  \(fill.address)  rev \(fill.rev)")
    }

    @MainActor
    @Test("A replacement instance's row is one get reads back: its id, name path and revision")
    func replacementRowResolves() throws {
        let fixture = try CommandFixture(fixture: "instances-fills.pen")
        let listing = try fixture.run("get", fixture.file.path, "Chip", "--instances", "--json")
        let report = try JSONDecoder().decode(InstanceReport.self, from: Data(listing.stdout.utf8))
        let replacement = try #require(report.instances.first { $0.placement == .replacement })

        let run = try fixture.run("get", fixture.file.path, replacement.id)
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdoutLines.first == "\(replacement.id)  \(replacement.address)  rev \(replacement.rev)")
    }

    // MARK: - Helpers

    /// The revision the library computes for a node.
    @MainActor
    private static func revision(of nodeID: String, in fixture: CommandFixture) throws -> String {
        let parsed = try PenParser.parse(contentsOf: fixture.file)
        return try #require(EditableDocument(from: parsed).revision(of: nodeID))
    }
}
