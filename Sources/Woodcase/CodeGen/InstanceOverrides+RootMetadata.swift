//
//  InstanceOverrides+RootMetadata.swift
//  Woodcase
//

import Foundation

extension InstanceOverrides {
    /// The Woodcase keys of a `ref` node's own `metadata.woodcase` that change what its
    /// component's root draws: an instance's override of its root, which the root takes
    /// key by key (``PenMetadata/instanceRoot(of:under:)``). A dash a file writes on a
    /// `ref` is read there, so no root override names it.
    ///
    /// A key that leaves the drawing as it was — the component's own dash restated, a
    /// `normal` blend, a lock — is not one.
    ///
    /// - Parameters:
    ///   - ref: The `ref` node's metadata, or `nil` for none.
    ///   - root: The component's root.
    /// - Returns: The keys, in ``PenMetadata/WoodcaseKey`` order.
    static func drawnRootKeys(of ref: PenMetadata?, on root: PenNode) -> [PenMetadata.WoodcaseKey] {
        let merged = PenMetadata.instanceRoot(of: root.common.metadata, under: ref)
        guard merged != root.common.metadata else { return [] }
        var instance = root
        instance.common.metadata = merged
        return PenMetadata.WoodcaseKey.allCases.filter { key in
            switch key {
            case .strokeDash: instance.strokeDash?.lengths != root.strokeDash?.lengths
            case .strokeDashOffset: instance.strokeDash?.phase != root.strokeDash?.phase
            case .strokeMiterLimit: instance.strokeMiterLimit != root.strokeMiterLimit
            case .blendMode: (instance.blendMode ?? .normal) != (root.blendMode ?? .normal)
            case .shadowSpread: instance.shadowSpreads != root.shadowSpreads
            case .spans: instance.textSpans != root.textSpans
            case .textDecoration: instance.textDecoration != root.textDecoration
            default: false
            }
        }
    }
}
