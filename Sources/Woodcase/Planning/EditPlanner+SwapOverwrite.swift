//
//  EditPlanner+SwapOverwrite.swift
//  Woodcase
//

import Foundation

extension EditPlanner {
    /// What a swap reports when a fill it moves replaces values the instance already
    /// stores under the new slot's key.
    ///
    /// - Parameters:
    ///   - stored: The entry under the key before the fill moves there.
    ///   - fill: The entry moving there.
    ///   - key: The new slot's key.
    ///   - slot: The slot's name.
    ///   - componentID: The component the instance will place.
    /// - Returns: The divergence, or `nil` when the move changes no stored value.
    static func overwriting(
        _ stored: [String: AnyCodable], with fill: [String: AnyCodable],
        under key: String, slot: String, to componentID: String
    ) -> WriteDivergence? {
        let replaced = fill.keys.filter { stored[$0] != nil && stored[$0] != fill[$0] }.sorted()
        guard !replaced.isEmpty else { return nil }
        let names = replaced.map { "`\($0)`" }.joined(separator: ", ")
        return WriteDivergence(
            kind: .overwrittenOverride,
            target: key,
            requested: "swapping to \(componentID), keeping the content of slot \(slot)",
            applied: "replacing \(names) under the key \(key)",
            note: "the content of slot \(slot) moved to the key \(key), replacing the \(names) "
                + "the instance already stored there; undo the swap to get it back"
        )
    }
}
