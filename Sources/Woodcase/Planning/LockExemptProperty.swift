//
//  LockExemptProperty.swift
//  Woodcase
//

import Foundation

/// A property a write may change on a locked node, or a node inside one: the one named
/// exception to the lock (``EditPlanner/refuseLockedWrites(_:in:)``).
///
/// A write that changes nothing but these is planned on any node, so unlocking is always
/// allowed, and so is locking a node already locked or inside a locked one. Every other
/// property is refused. The lock and the default text style mark are editor state that
/// changes nothing a renderer, code generation or Pen reads; visibility and the name are
/// exempt as Figma lets a locked layer be hidden, shown and renamed — by an agent as by a
/// person (Ben, 2026-10-29).
public enum LockExemptProperty: String, Friendly, CaseIterable {
    /// The lock itself, `common.locked` (``PenMetadata/WoodcaseKey/locked``).
    case locked
    /// The default text style mark, `kind.defaultTextStyle`
    /// (``PenMetadata/WoodcaseKey/defaultTextStyle``), which moving the default between
    /// texts writes on each.
    case defaultTextStyle
    /// Whether the node draws, `common.enabled`: the layer list's eye, which Figma lets a
    /// person use on a locked layer.
    case enabled
    /// The node's name, `common.name`: what the layer list shows, which Figma lets a
    /// person rename on a locked layer.
    case name

    /// The property path a write names it by.
    public var propertyPath: String {
        switch self {
        case .locked: PenMetadata.WoodcaseKey.locked.propertyPath
        case .defaultTextStyle: PenMetadata.WoodcaseKey.defaultTextStyle.propertyPath
        case .enabled: "common.enabled"
        case .name: "common.name"
        }
    }

    /// The Woodcase key that stores it, or `nil` for a property the format holds itself.
    var metadataKey: PenMetadata.WoodcaseKey? {
        switch self {
        case .locked: .locked
        case .defaultTextStyle: .defaultTextStyle
        case .enabled, .name: nil
        }
    }

    /// A node with every exempt property taken off, its metadata dropped when nothing else
    /// is left in it — so two nodes that differ only in exempt properties compare equal.
    ///
    /// - Parameter node: The node.
    /// - Returns: The node without its exempt properties.
    static func strippingAll(from node: PenNode) -> PenNode {
        var stripped = node
        stripped.common.enabled = nil
        stripped.common.name = nil
        guard var metadata = node.common.metadata else { return stripped }
        for key in allCases.compactMap(\.metadataKey) {
            metadata[woodcase: key] = nil
        }
        stripped.common.metadata = metadata.typedForWriting()
        return stripped
    }
}
