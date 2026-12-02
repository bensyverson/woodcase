//
//  EditableDocument+ChainOverrides.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Every `descendants` entry the instances of a chain hold for one node, in the
    /// order the expansion applies them: the instance the node sits directly inside
    /// first, the outermost last.
    ///
    /// Each instance's map is read under Pen's key for the node in *its* component, so a
    /// component's entry for content written into, or in place of, a nested instance's
    /// node is found. The instance directly around the node keys it by its id.
    ///
    /// - Parameters:
    ///   - nodeID: The node, by the id an address spells it with.
    ///   - chain: The `ref` node ids it sits inside, outermost first.
    /// - Returns: The entries, empty in the document's own tree.
    func overrides(of nodeID: String, insideInstances chain: [String]) -> [PenDescendantOverride] {
        var found: [PenDescendantOverride] = []
        // Settled outermost first, one step per instance, so a deep chain is not
        // re-read at every level.
        var enclosing: PenNode.RefData?
        for (index, element) in chain.enumerated() {
            let prefix = Array(chain[...index])
            enclosing = effectiveRefData(of: element, enclosedBy: enclosing)
                ?? refData(of: element, insideInstances: Array(chain[..<index]))
            guard let descendants = enclosing?.descendants, !descendants.isEmpty else { continue }
            let override: PenDescendantOverride?
            if index == chain.count - 1 {
                override = descendants[nodeID]
            } else {
                guard let componentID = componentRoot(ofInstanceChain: prefix) else { continue }
                let path = (chain[(index + 1)...] + [nodeID]).joined(separator: String(NodeAddress.separator))
                override = descendants[penKey(forDescendantPath: path, inComponent: componentID)]
            }
            if let override {
                found.append(override)
            }
        }
        return found.reversed()
    }
}
