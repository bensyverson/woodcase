//
//  EditableDocument+PlannedFillDetach.swift
//  Woodcase
//

import Foundation

/// A planned detach of the instances a stored ref's overrides write, and how it is
/// carried out.
///
/// An override is the whole of it, unless the run moves keys. Then each `ref` a fill
/// detach overrides is written once, with the override and any moved keys together
/// (``EditableDocument/refsRekeyedFromOutside(by:fills:besides:)``): the keys are read
/// from the `ref` as the override leaves it, so neither can undo the other, and no
/// override's target is judged while another `ref` is still to be written.
extension EditableDocument {
    /// One override that detaches, in place, the instances of the components a delete
    /// removes that a stored ref's `descendants` entry writes, and what the connector
    /// ends naming them name afterward.
    struct PlannedFillDetach: Friendly {
        /// The override: the entry's keys the detach changes, and the ones it removes,
        /// keyed as the ref's map stands.
        var override: EditOperation.OverrideDescendant

        /// What a connector end naming one of the instances, or a node drawn inside one,
        /// names once the override has run: expanded address → the copy's
        /// (``FillInstanceDetacher/endMapping``).
        var endMapping: [String: String]

        /// How the keys that reach the instances from outside move, for a fill written
        /// inside a component.
        var rekeys: [DetachRekey] = []

        /// How the keys naming the nodes the detached repoints were written over move.
        var moves: [RepointMove] = []

        /// Whether the run's key rewrite writes what ``override`` would, along with any
        /// keys it moves in the same map, so the override does not run on its own.
        var isRewrittenWhole = false
    }

    /// The edits a run of fill detaches is made of, connector rewrites left out: the
    /// overrides that stand on their own, then the key rewrites, which carry the rest.
    ///
    /// All are read from the document as it stands, before any of them runs.
    ///
    /// - Parameter fills: The fill detaches, from ``fillDetaches(deleting:besides:)``.
    /// - Returns: The edits, in the order they run.
    func fillDetachSteps(_ fills: [PlannedFillDetach]) -> [EditOperation] {
        fills.filter { !$0.isRewrittenWhole }.map { .overrideDescendant($0.override) }
            + keyRewrites(for: [], fills: fills)
    }

    /// Fill detaches with ``PlannedFillDetach/isRewrittenWhole`` set when the run moves
    /// any key.
    ///
    /// - Parameter fills: The fill detaches of one run.
    /// - Returns: The same detaches, marked.
    func markingRewrittenWhole(_ fills: [PlannedFillDetach]) -> [PlannedFillDetach] {
        let rewritten = Set(refsRekeyedFromOutside(by: [], fills: fills).map(\.refID))
        return fills.map { fill in
            var result = fill
            result.isRewrittenWhole = rewritten.contains(fill.override.refNodeID)
            return result
        }
    }

    /// The kinds of the `ref`s some fill detaches override, as their overrides leave
    /// them.
    ///
    /// - Parameter fills: The fill detaches, in the order they run.
    /// - Returns: Ref id → kind.
    func kindsFilled(by fills: [PlannedFillDetach]) -> [String: PenNode.Kind] {
        var result: [String: PenNode.Kind] = [:]
        for fill in fills {
            let id = fill.override.refNodeID
            guard case var .ref(data)? = result[id] ?? nodes[id]?.kind else { continue }
            var descendants = data.descendants ?? [:]
            let key = fill.override.descendantID
            let entry = descendants[key]?.properties ?? [:]
            let write = NodePropertyCodec.foldingNaturalOverrideKeys(
                fill.override.properties, unset: fill.override.unset, onto: entry
            )
            let properties = Self.merging(write.properties, into: entry, removing: write.unset)
            descendants[key] = properties.isEmpty ? nil : PenDescendantOverride(properties: properties)
            data.descendants = descendants.isEmpty ? nil : descendants
            result[id] = .ref(data)
        }
        return result
    }
}
