//
//  EditableDocument+DetachCopies.swift
//  Woodcase
//

import Foundation

/// What the detaches of one run write into one another's copies, and how the keys move
/// that name a node a repoint inside a copy was written over.
///
/// Such a repoint is written out as a replacement under its own id (``RepointMove``),
/// either by the detach that expands the copy, which detaches it too when its component
/// goes, or by another detach of the run, which turns the `ref` it was written over into
/// plain nodes.
extension EditableDocument {
    /// The moves of one repoint written out inside a detach's copy.
    ///
    /// Keys spell the copy's nodes two ways: from outside a detached `ref` that sits in a
    /// component, by the expansion's ids, which step through the `ref`; and on instances
    /// of a `ref` that stays a component, by the copy's new ids below it.
    ///
    /// - Parameters:
    ///   - position: Where a key naming the repointed node ends
    ///     (``RepointReplacement/position``), its first element the expansion's id of the
    ///     repointing `ref`, or the id a fill writes it with.
    ///   - replacementID: The replacement's id.
    ///   - plan: The detach whose copy holds the repoint.
    ///   - removed: For a repoint a delete detaches, the components it removes
    ///     (``RepointMove/detachedInto``).
    /// - Returns: The moves; empty where no instance can key the node.
    func copyMoves(
        of position: [String], replacementID: String, in plan: PlannedDetach, detachedInto removed: Set<String> = []
    ) -> [RepointMove] {
        let steps = { (list: [String]) in
            list.flatMap { $0.split(separator: NodeAddress.separator).map(String.init) }
        }
        var result: [RepointMove] = []
        if let reach = plan.outsideRekey?.reach, !reach.isEmpty {
            result.append(RepointMove(
                position: steps(position), replacementID: replacementID, reach: reach, detachedInto: removed
            ))
        }
        if case .component = plan.form, let host = position.first {
            let written = plan.idMapping[host] ?? host
            let below = (written == plan.refID ? [] : [written]) + position.dropFirst()
            result.append(RepointMove(
                position: steps(below), replacementID: replacementID,
                reach: componentsReaching([plan.refID]), detachedInto: removed
            ))
        }
        return result
    }

    /// The copies of a run of detaches, with the keys their instances hold moved by every
    /// detach of the run, whichever of them runs first.
    ///
    /// A repoint one detach writes out inside another's copy moves keys for both:
    /// whichever runs first rewrites them.
    ///
    /// - Parameters:
    ///   - plans: The detaches, each copy as its own expansion left it.
    ///   - fills: The slot-fill detaches of the same run, which move keys on every copy too.
    /// - Returns: The detaches, their copies and moves complete.
    func rekeyingSubtrees(of plans: [PlannedDetach], by fills: [PlannedFillDetach] = []) -> [PlannedDetach] {
        var result = plans
        for (index, plan) in plans.enumerated() {
            guard case let .component(rekey) = plan.form else { continue }
            let scope = rekeyScope(of: rekey.componentID, including: plans.map(\.subtree))
            for other in result.indices where other != index {
                rewrite(&result[other].subtree) { rekeying($0, by: rekey, scope: scope) }
            }
        }
        guard plans.count > 1 || !fills.isEmpty else { return result }
        // Every repoint written out is found before any copy is rewritten, so that each
        // is rewritten knowing all of them.
        let copies = result.map(\.subtree)
        let outsideRekeys = plans.compactMap(\.outsideRekey)
        for (index, plan) in plans.enumerated() {
            guard let outside = plan.outsideRekey else { continue }
            for other in plans.indices where other != index {
                guard let written = try? SlotJSON.json(of: copies[other]) else { continue }
                let expanded = Dictionary(
                    plans[other].idMapping.map { ($0.value, $0.key) }, uniquingKeysWith: min
                )
                for repoint in repointsWrittenOut(in: written, by: [outside], moves: plans.flatMap(\.moves)) {
                    var position = repoint.position
                    position[0] = expanded[position[0]] ?? position[0]
                    var moves = copyMoves(of: position, replacementID: repoint.replacementID, in: plans[other])
                    for move in moves.indices {
                        moves[move].alsoRenaming = outsideRekeys
                    }
                    result[index].moves += moves
                    result[other].moves += moves
                }
            }
        }
        let moves = result.flatMap(\.moves) + fills.flatMap(\.moves)
        let fillRekeys = fills.flatMap(\.rekeys)
        if !fillRekeys.isEmpty || !fills.flatMap(\.moves).isEmpty {
            let rekey = rekeying(by: fillRekeys, moves: moves)
            for index in result.indices {
                rewrite(&result[index].subtree, by: rekey)
            }
        }
        for (index, plan) in result.enumerated() where plan.outsideRekey != nil || !plan.moves.isEmpty {
            let rekey = rekeying(by: [plan.outsideRekey].compactMap(\.self), moves: moves)
            for other in result.indices where other != index {
                rewrite(&result[other].subtree, by: rekey)
            }
        }
        return result
    }

    /// Rewrites a copy through its raw .pen value, leaving it as it was when nothing in
    /// it changes.
    private func rewrite(_ subtree: inout PenNode, by transform: (AnyCodable) -> AnyCodable) {
        guard let written = try? SlotJSON.json(of: subtree) else { return }
        let moved = transform(written)
        guard moved != written, let decoded = SlotJSON.node(from: moved) else { return }
        subtree = decoded
    }
}
