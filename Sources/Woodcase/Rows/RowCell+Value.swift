//
//  RowCell+Value.swift
//  Woodcase
//

import Foundation

public extension RowCell {
    /// A property value as a cell, in the form `set`'s value rules read back as the
    /// same value.
    ///
    /// `set` types a bare word by how it looks — `240` a number, `true` a boolean, `[…]`
    /// JSON — so a *string* that looks like one of those is JSON-quoted here, as is any
    /// cell ``text(_:)`` would quote. A string prints otherwise exactly as the property
    /// holds it: `\$24,562.80` is the escaped literal `set` takes, and stays one
    /// backslash. A number prints in its shortest exact form, and a list or object as
    /// compact JSON whose whitespace — only ever inside its strings — is written as
    /// ` `-style escapes, so the cell stays one token and still parses as the same
    /// JSON.
    ///
    /// - Parameter value: The value, or `nil` for a path the node does not have.
    /// - Returns: `-` for `nil` and for `null` (an unset property); otherwise the cell.
    static func value(_ value: AnyCodable?) -> String {
        switch value {
        case .none, .null: absent
        case let .bool(flag): flag ? "true" : "false"
        case let .int(whole): String(whole)
        case let .double(fraction): number(fraction)
        case let .string(text): needsQuoting(text) || looksTyped(text) ? quoted(text) : text
        case let .some(container): compactJSON(container)
        }
    }

    // MARK: - Private

    /// A number with no decimal point when it is whole, and otherwise Swift's shortest
    /// form that reads back as the same `Double`.
    private static func number(_ value: Double) -> String {
        guard value.isFinite, value.rounded() == value, abs(value) < 1e15 else { return "\(value)" }
        return String(Int64(value))
    }

    /// Whether `set` would read the text bare as something other than a string: a
    /// keyword, JSON, or a number.
    private static func looksTyped(_ text: String) -> Bool {
        if ["null", "true", "false"].contains(text) {
            return true
        }
        guard let first = text.first else { return false }
        if first == "[" || first == "{" {
            return true
        }
        guard first.isNumber || first == "-" || first == "+" || first == "." else { return false }
        return Int(text) != nil || Double(text)?.isFinite == true
    }

    /// A list or object as compact JSON with sorted keys and its whitespace escaped.
    private static func compactJSON(_ value: AnyCodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return absent }
        var cell = ""
        for scalar in String(decoding: data, as: UTF8.self).unicodeScalars {
            if Character(scalar).isWhitespace {
                cell += String(format: "\\u%04x", scalar.value)
            } else {
                cell.unicodeScalars.append(scalar)
            }
        }
        return cell
    }
}
