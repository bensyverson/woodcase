//
//  TextSizeIgnoredCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// A `set` or an `override` that writes a width or a height onto an `auto` text applies it,
/// and warns that it will not take effect until the text's growth is fixed — Pen sets an
/// auto text at its own size (Ben's ruling, 2026-12-05). The write never changes the growth
/// on its own.
///
/// `text-spans.pen`: `Board/Styled`, an auto text. `text-spans-instance.pen`: a `Card`
/// component holding the auto text `Title`, and its instance `First`.
@Suite("woodcase warns when a size on an auto text will not take effect")
struct TextSizeIgnoredCommandTests {
    @Test("set of a width on an auto text applies it, warns, and names the growth that wraps at it")
    func setWarns() throws {
        let fixture = try CommandFixture(fixture: "text-spans.pen")
        let run = try fixture.run("set", fixture.file.path, "Board/Styled", "kind.width=120")
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stderr.contains("text-size-ignored"), "\(run.stderr)")
        #expect(run.stderr.contains("kind.width=120"), "\(run.stderr)")
        #expect(run.stderr.contains("kind.textGrowth=fixed-width"), "\(run.stderr)")
        guard case let .text(data)? = try PenFileProbe(fixture.file).node("Board/Styled")?.kind else {
            Issue.record("Styled is not a text")
            return
        }
        #expect(data.width == .fixed(120))
        #expect(data.textGrowth == nil, "the write does not change the growth on its own")
    }

    @Test("set says nothing when the growth it writes makes the size take effect, and warns when it makes it auto")
    func setFollowsTheGrowthItWrites() throws {
        let fixture = try CommandFixture(fixture: "text-spans.pen")
        let fixed = try fixture.run("set", fixture.file.path, "Board/Styled", "kind.width=120", "kind.textGrowth=fixed-width")
        #expect(fixed.status == 0, "\(fixed.stderr)")
        #expect(!fixed.stderr.contains("text-size-ignored"), "\(fixed.stderr)")
        let auto = try fixture.run("set", fixture.file.path, "Board/Styled", "kind.height=40", "kind.textGrowth=auto")
        #expect(auto.status == 0, "\(auto.stderr)")
        #expect(auto.stderr.contains("text-size-ignored"), "\(auto.stderr)")
    }

    @Test("set says nothing about a size it did not write")
    func setQuietWithoutSize() throws {
        let fixture = try CommandFixture(fixture: "text-spans.pen")
        let sized = try fixture.run("set", fixture.file.path, "Board/Styled", "kind.width=120")
        #expect(sized.stderr.contains("text-size-ignored"), "\(sized.stderr)")
        let run = try fixture.run("set", fixture.file.path, "Board/Styled", "kind.fontSize=20")
        #expect(run.status == 0, "\(run.stderr)")
        #expect(!run.stderr.contains("text-size-ignored"), "\(run.stderr)")
    }

    @Test("--json carries the warning too")
    func setWarnsInJSON() throws {
        let fixture = try CommandFixture(fixture: "text-spans.pen")
        let run = try fixture.run("set", fixture.file.path, "Board/Styled", "kind.height=40", "--json")
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("text-size-ignored"), "\(run.stdout)")
    }

    @Test("override of a width on an auto text inside an instance warns, naming an override to write")
    func overrideWarns() throws {
        let fixture = try CommandFixture(fixture: "text-spans-instance.pen")
        let run = try fixture.run("override", fixture.file.path, "First/Title", "width=120")
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stderr.contains("text-size-ignored"), "\(run.stderr)")
        #expect(run.stderr.contains("woodcase override <file> Ins01/Ttl01 textGrowth=fixed-width"), "\(run.stderr)")
    }

    @Test("override says nothing when it writes no size")
    func overrideQuiet() throws {
        let fixture = try CommandFixture(fixture: "text-spans-instance.pen")
        let sized = try fixture.run("override", fixture.file.path, "First/Title", "width=120")
        #expect(sized.stderr.contains("text-size-ignored"), "\(sized.stderr)")
        let run = try fixture.run("override", fixture.file.path, "First/Title", "content=Other words")
        #expect(run.status == 0, "\(run.stderr)")
        #expect(!run.stderr.contains("text-size-ignored"), "\(run.stderr)")
    }

    @Test("lint names the ignored width")
    func lintNamesIt() throws {
        let fixture = try CommandFixture(fixture: "text-spans.pen")
        _ = try fixture.run("set", fixture.file.path, "Board/Styled", "kind.width=120")
        let lint = try fixture.run("lint", fixture.file.path)
        #expect(lint.stdout.contains("text-size-ignored"), "\(lint.stdout)")
    }
}
