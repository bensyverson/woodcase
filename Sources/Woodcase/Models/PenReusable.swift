//
//  PenReusable.swift
//  Woodcase
//

import Foundation

/// What a node's `reusable` key holds (format 2.25).
///
/// Usually a flag. On a variants set it is the axes and their values, and on a
/// component inside one the values that select it. Woodcase keeps both axis forms as
/// written and does not resolve them yet, so only ``flag(_:)`` `true` makes a
/// component. A boolean literal is that flag, so `common.reusable == true` asks
/// exactly that.
public enum PenReusable: Friendly, ExpressibleByBooleanLiteral {
    /// Whether the node is a component.
    case flag(Bool)
    /// A variants set's axes, each with its values, the first the default.
    case variantAxes([String: [String]])
    /// The axis values that select a component inside a variants set.
    case variantValues([String: String])

    /// Creates the flag form.
    ///
    /// - Parameter value: Whether the node is a component.
    public init(booleanLiteral value: Bool) {
        self = .flag(value)
    }

    /// Decodes a boolean or an axis map.
    ///
    /// - Parameter decoder: The decoder positioned at the value.
    /// - Throws: `DecodingError` for any other shape.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
        } else if let values = try? container.decode([String: String].self) {
            self = .variantValues(values)
        } else if let axes = try? container.decode([String: [String]].self) {
            self = .variantAxes(axes)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "reusable takes true, false or a map of variant axes"
            )
        }
    }

    /// Encodes the value as the file spells it.
    ///
    /// - Parameter encoder: The encoder to write to.
    /// - Throws: Whatever the encoder throws.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .flag(flag): try container.encode(flag)
        case let .variantAxes(axes): try container.encode(axes)
        case let .variantValues(values): try container.encode(values)
        }
    }
}
