//
//  EditOperation+StrokeDashMark.swift
//  Woodcase
//

import Foundation

extension EditOperation.SetProperties {
    /// This write with the mark of a native dash named among its keys when applying it to
    /// `node` removes the mark, so an inverse read key by key restores it with the dash.
    ///
    /// - Parameter node: The node the write is about to patch.
    /// - Returns: The same write, naming `extras.strokeDash` as `null` where it drops it;
    ///   unchanged otherwise, and for a write the node refuses.
    func namingRemovedStrokeDashMark(on node: PenNode) -> EditOperation.SetProperties {
        let field = NodePropertyCodec.nativeDashField
        guard node.extras[field] != nil,
              let patched = try? NodePropertyCodec.setting(properties, on: node),
              patched.extras[field] == nil
        else { return self }
        var named = self
        named.properties[PenNode.strokeDashMarkPath] = .null
        return named
    }
}
