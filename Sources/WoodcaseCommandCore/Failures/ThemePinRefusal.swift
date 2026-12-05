//
//  ThemePinRefusal.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// Refuses a `vars set --theme` pin that names an axis or option the document lacks,
/// unless `--add-option` says the new name is meant.
///
/// `--theme scheme=nihgt` used to append `nihgt` to the scheme axis and pin the value
/// there, at exit 0: a typo that grows the theme and reads as success. Growing a theme
/// is legitimate — it is how one starts — so it stays one flag away rather than
/// impossible.
enum ThemePinRefusal {
    /// The flag that lets a pin create what it names.
    static let flag = "--add-option"

    /// Throws when the pin names an axis or option the document does not have.
    ///
    /// - Parameters:
    ///   - pin: The `--theme` axes and options.
    ///   - document: The document the values are written to.
    /// - Throws: ``CommandFailure`` with ``ExitCode/usage`` for the first new name, in
    ///   axis order, leading with the near existing name when there is one.
    static func refuseNewNames(in pin: [String: String], of document: EditableDocument) throws {
        let themes = document.themes ?? [:]
        for (axis, option) in pin.sorted(by: { $0.key < $1.key }) {
            guard let options = themes[axis] else {
                let near = NearMiss.nearest(to: axis, among: Array(themes.keys), limit: 1)
                throw refusal(
                    "--theme \(axis)=\(option): this document has no \(axis) axis",
                    near: near.first,
                    known: "its axes are \(listing(themes.keys.sorted()))",
                    creates: "the \(axis) axis with the option \(option)"
                )
            }
            guard !options.contains(option) else { continue }
            let near = NearMiss.nearest(to: option, among: options, limit: 1)
            throw refusal(
                "--theme \(axis)=\(option): the \(axis) axis has no option \(option)",
                near: near.first,
                known: "its options are \(listing(options))",
                creates: "\(option) as a new option of \(axis)"
            )
        }
    }

    // MARK: - Private

    /// The failure for one new name.
    private static func refusal(_ statement: String, near: String?, known: String, creates: String) -> CommandFailure {
        let lead = near.map { "\(statement); did you mean `\($0)`?" } ?? "\(statement)."
        return CommandFailure(
            message: "\(lead) \(known.prefix(1).uppercased() + known.dropFirst()). Nothing was written. "
                + "Pass \(flag) to create \(creates).",
            exitCode: .usage
        )
    }

    /// Names joined for a sentence, or `none` for no names.
    private static func listing(_ names: [String]) -> String {
        names.isEmpty ? "none" : names.joined(separator: ", ")
    }
}
