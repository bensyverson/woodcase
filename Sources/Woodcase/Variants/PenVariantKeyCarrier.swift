//
//  PenVariantKeyCarrier.swift
//  Woodcase
//

import Foundation

/// Carries an instance's overrides over to the variant it draws, as Pen does when it
/// loads a file or switches a variant (`project/2026-12-03-pen-variants.md`).
///
/// A key the variant holds applies as written. One naming a node another variant of the
/// set wrote itself applies to the only node of the drawn variant's expansion with the
/// same name; for a key of several steps, the first is carried this way and the rest
/// kept. Any other key is left as written, for the expansion to drop.
struct PenVariantKeyCarrier: Friendly {
    /// The variant drawn, with its subtree and any alias overrides.
    let variant: PenNode

    /// The registry's component loops and variants sets.
    let loops: ComponentLoopIndex

    /// An instance's `descendants`, each key as the drawn variant takes it. Where a
    /// carried key and a written one reach one node, the written one's properties win.
    ///
    /// - Parameters:
    ///   - overrides: Key → override, as written.
    ///   - lookup: The component an id names, with its children, or `nil`.
    /// - Returns: The overrides; `overrides` itself when the node drawn is no variant.
    func carrying(
        _ overrides: [String: PenDescendantOverride],
        lookup: (String) -> PenNode?
    ) -> [String: PenDescendantOverride] {
        let variants = loops.variants
        guard !overrides.isEmpty, let owner = variants.setOfMember[variant.id],
              let set = variants.sets[owner]
        else { return overrides }
        let drawn = PenOverrideKeyResolver(component: variant, loops: loops, lookup: lookup)
        var others: [PenOverrideKeyResolver]?
        var written: [String: PenDescendantOverride] = [:]
        var carried: [String: PenDescendantOverride] = [:]
        for (key, override) in overrides.sorted(by: { $0.key < $1.key }) {
            guard drawn.target(of: key) == nil else {
                written[key] = override
                continue
            }
            let sources = others ?? set.members.filter { $0.id != variant.id }.compactMap { member in
                lookup(member.id).map { PenOverrideKeyResolver(component: $0, loops: loops, lookup: lookup) }
            }
            others = sources
            if let found = Self.carried(key, from: sources, to: drawn) {
                carried[found] = override
            } else {
                written[key] = override
            }
        }
        return written.merging(carried) { own, other in PenRefExpander.merging(own, over: other) }
    }

    /// The key of the drawn variant a key of another variant carries to, or `nil`.
    private static func carried(
        _ key: String,
        from sources: [PenOverrideKeyResolver],
        to drawn: PenOverrideKeyResolver
    ) -> String? {
        let steps = key.split(separator: NodeAddress.separator, maxSplits: 1).map(String.init)
        guard let first = steps.first,
              let name = sources.lazy.compactMap({ $0.nameWritten(under: first) }).first,
              let found = drawn.onlyKey(named: name)
        else { return nil }
        return steps.count > 1 ? "\(found)\(NodeAddress.separator)\(steps[1])" : found
    }
}
