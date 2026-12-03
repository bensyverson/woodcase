//
//  PenLayoutIncludeStrokeMigrationRule.swift
//  Woodcase
//

import Foundation

/// Drops `layoutIncludeStroke` from a document older than format 2.26, as Pen drops it.
///
/// Woodcase never modeled the key, and neither does any version Pen writes today. A 2.26
/// file that holds one keeps it like any other unknown key.
public struct PenLayoutIncludeStrokeMigrationRule: PenMigrationRule {
    /// Creates the rule.
    public init() {}

    /// Format 2.26.
    public let target = PenFormatVersion(major: 2, minor: 26)

    private static let key = "layoutIncludeStroke"

    /// Whether a document's bytes could hold the key.
    ///
    /// - Parameter data: The raw bytes of a .pen file.
    /// - Returns: `false` when the bytes never spell it.
    public func mayApply(to data: Data) -> Bool {
        data.range(of: Data("\"\(Self.key)\"".utf8)) != nil
    }

    /// Removes the key from one node, or one override.
    public func apply(toNode node: inout [String: AnyCodable], id: String?, diagnostics: PenDiagnosticCollector?) {
        guard let value = node.removeValue(forKey: Self.key) else { return }
        diagnostics?.notice(
            "Dropped \(Self.key) \(PenPostIt.json(value)): Pen no longer keeps it.", stage: .migration, nodeID: id
        )
    }
}
