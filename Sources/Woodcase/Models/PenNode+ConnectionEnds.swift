//
//  PenNode+ConnectionEnds.swift
//  Woodcase
//

import Foundation

public extension PenNode.ConnectionData {
    /// A connection's two ends as a file stores them: in `metadata.woodcase.connector`
    /// (``PenMetadata/WoodcaseKey/connector``) of the `path` the connection is written as.
    ///
    /// ```json
    /// {"source": {"path": "rA", "anchor": "right"},
    ///  "target": {"path": "card/title", "anchor": "left"}}
    /// ```
    struct Ends: Friendly {
        /// Creates the ends.
        ///
        /// - Parameters:
        ///   - source: Where the connector starts.
        ///   - target: Where the connector ends.
        public init(source: Endpoint, target: Endpoint) {
            self.source = source
            self.target = target
        }

        /// Where the connector starts.
        public var source: Endpoint
        /// Where the connector ends.
        public var target: Endpoint
    }

    /// The connection's two ends, as a file stores them.
    var ends: Ends {
        Ends(source: source, target: target)
    }
}

extension PenNode.ConnectionData.Ends {
    /// The ends as the JSON value `metadata.woodcase.connector` holds.
    ///
    /// - Returns: The value.
    /// - Throws: Whatever encoding an endpoint's extras throws.
    func metadataValue() throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: JSONEncoder().encode(self))
    }

    /// The ends a `metadata.woodcase.connector` value holds.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - mode: How strictly to read it: an authored end may carry no key an end does
    ///     not claim.
    /// - Throws: `DecodingError` when the value is not two ends, each with a path and a
    ///   known anchor.
    init(metadataValue value: AnyCodable, mode: PenDecodingMode) throws {
        let decoder = JSONDecoder()
        decoder.userInfo[PenDecodingMode.userInfoKey] = mode
        self = try decoder.decode(Self.self, from: JSONEncoder().encode(value))
    }
}
