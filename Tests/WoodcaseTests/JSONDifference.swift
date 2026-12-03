//
//  JSONDifference.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// Every place two JSON values differ, one line each: `- path` for what only the first
/// has, `+ path value` for what only the second has, and `~ path value` for a changed
/// value, showing the second's.
enum JSONDifference {
    static func lines(from before: AnyCodable, to after: AnyCodable, at path: String = "") -> [String] {
        switch (before, after) {
        case let (.dictionary(old), .dictionary(new)):
            Set(old.keys).union(new.keys).sorted().flatMap { key -> [String] in
                let here = path.isEmpty ? key : "\(path).\(key)"
                guard let value = old[key] else { return ["+ \(here) \(PenPostIt.json(new[key] ?? .null))"] }
                guard let other = new[key] else { return ["- \(here)"] }
                return lines(from: value, to: other, at: here)
            }
        case let (.array(old), .array(new)) where old.count == new.count:
            zip(old, new).enumerated().flatMap { index, pair in
                lines(from: pair.0, to: pair.1, at: "\(path)[\(index)]")
            }
        default:
            before == after ? [] : ["~ \(path) \(PenPostIt.json(after))"]
        }
    }

    /// A JSON document as a value.
    static func value(_ data: Data) throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: data)
    }
}
