//
//  EditableDocument+Stranded.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// The instances deleting some nodes would leave without their component: those
    /// outside them, a slot fill's included, of a component they are or hold. An editor
    /// asks this before it offers the delete, and again with
    /// ``strandedInstances(deletingPage:)`` for a page.
    ///
    /// The set is weighed over every node given at once, so an instance in one of them of
    /// a component in another is not in it.
    ///
    /// - Parameter nodeIDs: Stored node ids; one naming nothing is ignored.
    /// - Returns: The instances, a fill's by expanded address.
    func strandedInstances(deleting nodeIDs: [String]) -> [String] {
        strandedInstances(removing: Set(nodeIDs.filter { node(id: $0) != nil }.flatMap(descendantIDs(of:))))
    }
}

extension EditableDocument {
    /// ``strandedInstances(deleting:)`` for a whole set of nodes, descendants included.
    ///
    /// - Parameter removed: Every node going away.
    func strandedInstances(removing removed: Set<String>) -> [String] {
        var seen: Set<String> = []
        return removed.filter { componentRegistry[$0] != nil }.sorted().flatMap { componentID in
            instanceIDs(ofComponent: componentID).filter { !removed.contains($0) }
                + instanceIDsInFills(of: [componentID], outside: removed)
        }.filter { seen.insert($0).inserted }
    }

    /// The components a delete must move out of its way for no instance to be stranded:
    /// each one among the removed nodes that is used outside them, and then any that a
    /// moved one uses, which moving it puts outside.
    ///
    /// A component inside another that moves goes with it, so none returned holds another.
    /// A variant used outside takes its set when the set is removed too: out of it, its
    /// axis values would select nothing (``refuseVariantMove(of:into:)``).
    ///
    /// - Parameter roots: The nodes asked to be deleted, with everything under them.
    /// - Returns: The components, in document order.
    func componentsToKeep(removing roots: [String]) -> [String] {
        let doomed = Set(roots.flatMap(descendantIDs(of:)))
        var movers: [String] = []
        while true {
            let gone = doomed.subtracting(movers.flatMap(descendantIDs(of:)))
            let needed = gone.filter { id in
                componentRegistry[id] != nil
                    && !(instanceIDs(ofComponent: id).allSatisfy(gone.contains)
                        && instanceIDsInFills(of: [id], outside: gone).isEmpty)
            }
            guard !needed.isEmpty else { break }
            movers.append(contentsOf: needed.map { id in
                variantSetID(owning: id).flatMap { gone.contains($0) ? $0 : nil } ?? id
            })
            let asked = Set(movers)
            movers.removeAll { id in ancestors(of: id).contains(where: asked.contains) }
        }
        let kept = Set(movers)
        return nodeIDsInDocumentOrder().filter(kept.contains)
    }
}
