//
//  LintReport.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// What `woodcase lint` prints as text: the document revision it read, and the findings.
///
/// The revision is `lint`'s `docrev`, the same word every other read puts on its header
/// line, so a reader pinning `--guard` on what it just linted needs no second call. The
/// `--json` forms stay what `doc.lint()` in a script returns — a bare array of
/// findings, or a check → count object — because the two are one contract
/// (``Woodcase/LintFormatter/json(_:)``) and a bare array has no room for a key.
struct LintReport: Friendly {
    /// The document revision the findings were read at.
    let documentRevision: String

    /// The findings that survived `--exclude` and `--severity`, in document order.
    let findings: [LintFinding]

    /// The header line: `docrev <revision>  N findings`.
    var header: String {
        "docrev \(documentRevision)  \(findings.count) \(findings.count == 1 ? "finding" : "findings")"
    }

    /// The text form: the header, then the findings' rows under their column names.
    ///
    /// A clean file prints the header alone, so a `docrev` is always there to read.
    var text: String {
        findings.isEmpty ? header : header + "\n" + LintFormatter.text(findings)
    }

    /// The `--summary` text form: the header, then one row per check that fired.
    var summaryText: String {
        findings.isEmpty ? header : header + "\n" + LintFormatter.summary(findings)
    }
}
