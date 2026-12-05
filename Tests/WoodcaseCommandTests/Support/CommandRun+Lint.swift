//
//  CommandRun+Lint.swift
//  WoodcaseCommandTests
//

import Foundation

extension CommandRun {
    /// What `lint` printed under its `docrev <revision>  N findings` header line: the
    /// column-name row and the findings, or nothing for a clean file.
    var lintBody: [String] {
        Array(stdoutLines.dropFirst())
    }

    /// Whether `lint` printed its header line and nothing under it.
    var isCleanLint: Bool {
        stdoutLines.count == 1 && stdoutLines[0].hasPrefix("docrev ") && stdoutLines[0].hasSuffix("  0 findings")
    }
}
