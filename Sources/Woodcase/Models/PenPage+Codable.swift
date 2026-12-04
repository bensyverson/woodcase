//
//  PenPage+Codable.swift
//  Woodcase
//

import Foundation

/// A page's wire form: `type`, `id`, `name`, `children`, and whatever else the file wrote.
public extension PenPage {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case type, id, name, children
    }

    /// The first of a page's own keys — `children`, `id`, `name`, `type` — that extras
    /// hold, and would be written over, or `nil`.
    internal static func ownKey(in extras: PenExtras) -> String? {
        CodingKeys.allCases.map(\.rawValue).sorted().first { extras[$0] != nil }
    }

    /// Decodes a page object.
    ///
    /// - Parameter decoder: The page object's decoder. In ``PenDecodingMode/authoring``
    ///   an unclaimed key is refused; in ``PenDecodingMode/file`` it is kept.
    /// - Throws: `DecodingError` for a `type` other than `page`, or a modeled key of the
    ///   wrong shape.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        guard type == Self.typeName else {
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container, debugDescription: "expected a page, found a \(type) node"
            )
        }
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        children = try container.decodeIfPresent([PenNode].self, forKey: .children) ?? []
        extras = try PenExtras.capture(from: decoder, claiming: CodingKeys.self, describing: "a page")
    }

    /// Encodes the page, extras included. An empty page writes no `children`, as Pen does.
    ///
    /// - Parameter encoder: The encoder to write to.
    /// - Throws: Whatever the encoder throws.
    func encode(to encoder: Encoder) throws {
        try extras.encode(into: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.typeName, forKey: .type)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(name, forKey: .name)
        if !children.isEmpty {
            try container.encode(children, forKey: .children)
        }
    }
}
