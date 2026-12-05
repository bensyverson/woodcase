//
//  LintFormatterTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

struct LintFormatterTests {
    private let nodeFinding = LintFinding(
        check: .clipped,
        severity: .warning,
        nodeID: "Ovr01",
        path: "Root/Overflows",
        message: "160,20 80×40 sits partly outside Root (200×100)"
    )

    private let documentFinding = LintFinding(
        check: .pipeline,
        severity: .error,
        nodeID: nil,
        path: nil,
        message: "[migration] Format version 2.13 has never been observed"
    )

    /// The shape changed with the one row shape (leaf 3HsmAU): a header row, the message
    /// JSON-quoted because it holds spaces, and the address last — path, then id — so a
    /// row splits the same way every other listing's does.
    @Test("A finding is one row under a header: severity, check, message, path, id")
    func textNamesTheNode() {
        #expect(
            LintFormatter.text([nodeFinding]) == """
            severity  check  message  path  id
            warning  clipped  "160,20 80×40 sits partly outside Root (200×100)"  Root/Overflows  Ovr01
            """
        )
    }

    /// Shape change (leaf 3HsmAU): `document` became `-` in both address cells.
    @Test("A document-level finding has no address: - in both of its cells")
    func textOfDocumentFinding() {
        #expect(
            LintFormatter.text([documentFinding]).split(separator: "\n").last
                == #"error  pipeline  "[migration] Format version 2.13 has never been observed"  -  -"#
        )
    }

    @Test("Findings are one row each under one header, in the order given")
    func textJoinsLines() {
        let text = LintFormatter.text([documentFinding, nodeFinding])
        let lines = text.components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[1].hasPrefix("error  pipeline"))
        #expect(lines.map { RowCell.cells(in: $0).count } == [5, 5, 5])
        #expect(!text.hasSuffix("\n"))
    }

    @Test("No findings is no output at all")
    func textOfNothing() {
        #expect(LintFormatter.text([]).isEmpty)
    }

    @Test("The JSON form is the findings array, and decodes back to the same findings")
    func jsonRoundTrips() throws {
        let json = try LintFormatter.json([documentFinding, nodeFinding])
        let decoded = try JSONDecoder().decode([LintFinding].self, from: Data(json.utf8))
        #expect(decoded == [documentFinding, nodeFinding])
        #expect(json.hasPrefix("["))
    }

    @Test("No findings is an empty JSON array")
    func jsonOfNothing() throws {
        #expect(try LintFormatter.json([]) == "[]")
    }

    @Test("Every check has a stable id and a summary a reader can act on")
    func checksAreNamed() {
        #expect(LintCheck.allCases.map(\.rawValue).sorted() == [
            "artboard-overlap",
            "broken-ref",
            "clipped",
            "codegen-prop-path",
            "codegen-role",
            "codegen-unmapped-override",
            "collapsed-absolute-frame",
            "collapsed-text",
            "component-loop",
            "connection-across-pages",
            "connection-end-missing",
            "connection-style-ignored",
            "duplicate-name",
            "empty-fit-content",
            "fill-in-fit-parent",
            "import-not-followed",
            "import-not-found",
            "import-unreadable",
            "mesh-gradient-distorted",
            "mesh-gradient-dropped",
            "metadata-old-style",
            "note-state",
            "note-unsized",
            "override-key-unread",
            "override-target-not-found",
            "override-value-rejected",
            "page-key-stripped",
            "page-name-blank",
            "paint-blend-lowest",
            "pen-drops-override",
            "per-side-stroke-on-shape",
            "pipeline",
            "shader-not-drawn",
            "shadow-spread-stale",
            "spans-stale",
            "stroke-dash-ignored",
            "text-overflow",
            "text-size-ignored",
            "text-style-stripped",
            "text-without-fill",
            "unknown-icon",
            "unknown-icon-library",
            "unresolved-variable",
            "variant-no-match",
            "variant-shadowed",
            "variant-undeclared",
        ])
        for check in LintCheck.allCases {
            #expect(!check.summary.isEmpty)
        }
    }
}
