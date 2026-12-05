//
//  RefusalReviewProbeTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase

/// Review probes for audit F2 (xm6QFi): a refusal must catch the typo on every path, and
/// must never refuse a name the document already uses.
@Suite("Refusals hold on nested instances and never refuse a name in use")
struct RefusalReviewProbeTests {
    /// A card component holding an instance of a badge component, and one card instance.
    private static let nested = """
    {
      "version": "2.26",
      "children": [
        {"type": "frame", "id": "Bdg01", "name": "Badge", "reusable": true, "width": 40, "height": 20,
         "children": [{"type": "text", "id": "BdT01", "name": "Label", "content": "New"}]},
        {"type": "frame", "id": "Crd01", "name": "Card", "reusable": true, "x": 100, "width": 200, "height": 100,
         "children": [{"type": "ref", "id": "CrB01", "name": "badge", "ref": "Bdg01"}]},
        {"type": "ref", "id": "Ins01", "name": "card", "ref": "Crd01", "x": 400}
      ]
    }
    """

    /// A fixture whose file is ``nested``.
    private func nestedFixture() throws -> CommandFixture {
        let fixture = try CommandFixture(fixture: "banking.pen")
        try Data(Self.nested.utf8).write(to: fixture.file)
        return fixture
    }

    @Test("override refuses a typo on a nested instance's root, as it does on the instance's own root")
    func nestedInstanceRootTypoIsRefused() throws {
        let fixture = try nestedFixture()
        let before = try Data(contentsOf: fixture.file)
        let run = try fixture.run("override", fixture.file.path, "Ins01/CrB01", "contnet=1", "--as", "ana")
        #expect(run.status == 2, "\(run.stdout)\(run.stderr)")
        #expect(try Data(contentsOf: fixture.file) == before, "the refused write changed the file")
    }

    @Test(
        "override still takes a nested instance's own keys and its component root's",
        arguments: ["width=10", "fill=#ff0000", "opacity=0.5", "layout=vertical"]
    )
    func nestedInstanceRootPropertyIsTaken(assignment: String) throws {
        let fixture = try nestedFixture()
        let run = try fixture.run("override", fixture.file.path, "Ins01/CrB01", assignment, "--as", "ana")
        #expect(run.status == 0, "\(run.stderr)")
    }

    @Test("override lets a key through on a nested instance whose component cannot be resolved")
    func unresolvedNestedInstanceIsLetThrough() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("override", fixture.file.path, "aqCub/URnQO", "width=10", "--as", "ana")
        #expect(run.status == 0, "\(run.stderr)")
    }

    @Test(
        "vars set --theme takes an axis option the variables already pin values to",
        .disabled("Vevyhm: ThemePinRefusal reads only `themes`")
    )
    func themeOptionInUseIsTaken() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let document = """
        {
          "version": "2.26",
          "children": [{"type": "frame", "id": "F1", "name": "Card", "width": 100, "height": 100, "fill": "$brand"}],
          "variables": {
            "brand": {"type": "color", "value": [{"value": "#ffffff"}, {"value": "#000000", "theme": {"mode": "dark"}}]}
          }
        }
        """
        try Data(document.utf8).write(to: fixture.file)
        let run = try fixture.run("vars", "set", fixture.file.path, "brand=#111111", "--theme", "mode=dark", "--as", "ana")
        #expect(run.status == 0, "\(run.stderr)")
    }
}
