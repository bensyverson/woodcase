//
//  EditPlanner+SlotContentOverride.swift
//  Woodcase
//

import Foundation

extension EditPlanner {
    /// An override of content an instance wrote into its own slot, spelled for the node it
    /// is rewritten into (``EditableDocument/slotFillRewrite(of:)``), which holds its own
    /// values: there is no `descendants` entry to fold a key against or to unset it from.
    ///
    /// A Woodcase-owned key becomes a write of the node's `metadata`, which the rewrite lays
    /// over what the node holds, so an unset one is written as the `null` that removes it. A
    /// dash goes where the node keeps its own: the native key for one that writes it.
    ///
    /// - Parameters:
    ///   - properties: The keys the caller writes, raw-keyed.
    ///   - unset: The keys the caller removes, raw-keyed.
    ///   - node: The content node, if the document can say.
    /// - Returns: The write the slot rewrite applies.
    static func slotContentWrite(
        _ properties: [String: AnyCodable], unset: [String], on node: PenNode?
    ) -> (properties: [String: AnyCodable], unset: [String]) {
        let routed = NodePropertyCodec.routingDash(
            properties, unset: unset,
            isNative: node?.writesNativeDash == true,
            holdsMetadataDash: node?.common.metadata?[woodcase: .strokeDash] != nil
                && node?.writesNativeDash != true,
            nullUnsets: true
        )
        var writes = routed.properties
        var removals: [String] = []
        for key in routed.unset {
            if NodePropertyCodec.naturalOverrideKey(key) == nil {
                removals.append(key)
            } else {
                writes[key] = .null
            }
        }
        return NodePropertyCodec.foldingNaturalOverrideKeys(writes, unset: removals)
    }
}
