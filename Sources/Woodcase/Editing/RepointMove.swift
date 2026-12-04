//
//  RepointMove.swift
//  Woodcase
//

import Foundation

/// How the keys naming a repointed node move once a detach writes the repoint out as a
/// replacement (``RepointReplacement``).
///
/// Pen keys a replacement by its own id, as a node of whoever wrote the entry: that id
/// alone on an instance of the component holding the repointing `ref`, and further out
/// the path to the `ref`, then that id
/// (`project/2026-12-02-slot-override-keys-0.3.22.md`).
///
/// Only a key ending on the repointed node moves. A longer one names what the component
/// repointed away from held, which the repoint never showed, and moves as any other key.
struct RepointMove: Friendly {
    /// The steps a key naming the repointed node ends in: the repointing `ref`, then
    /// Pen's key for the node on an instance of the component it places.
    var position: [String]

    /// The replacement's id.
    var replacementID: String

    /// The components whose instances can key the repointed node.
    var reach: Set<String>

    /// For a repoint a delete detaches, which leaves a plain copy in the node's place:
    /// the components the delete removes. A repoint of the node written further out has
    /// no `ref` left to repoint, so it is written out too, unless it names one of these
    /// and is detached itself. Empty where the node stays a `ref`.
    var detachedInto: Set<String> = []

    /// For a replacement that one detach of a run writes into another's copy: every
    /// rekey of the run. The first of them to run moves the key, and the replacement is
    /// in the document only once all have, so the key takes all their renames then.
    var alsoRenaming: [DetachRekey] = []

    /// Where in a key's steps this move's position starts, or `nil` when the key does
    /// not name the repointed node.
    ///
    /// - Parameters:
    ///   - steps: The key's steps.
    ///   - componentID: The component the instance carrying the key places.
    private func start(in steps: [String], ofInstanceOf componentID: String) -> Int? {
        guard reach.contains(componentID), steps.count >= position.count,
              Array(steps.suffix(position.count)) == position
        else { return nil }
        return steps.count - position.count
    }

    /// Whether a repoint of `target` written under a key is left with no `ref` to
    /// repoint, and nothing else writes it out.
    static func strands(
        repointOf target: String, under key: String, ofInstanceOf componentID: String, in moves: [RepointMove]
    ) -> Bool {
        let steps = key.split(separator: NodeAddress.separator).map(String.init)
        return moves.contains { move in
            !move.detachedInto.isEmpty && !move.detachedInto.contains(target)
                && move.start(in: steps, ofInstanceOf: componentID) != nil
        }
    }

    /// A key after the moves, or `nil` when none of them moves it.
    ///
    /// Where repoints are written over one another, the outermost replacement is what
    /// the key names: the one whose position starts earliest.
    ///
    /// - Parameters:
    ///   - key: The key as it stands.
    ///   - componentID: The component the instance carrying the key places.
    ///   - moves: The moves.
    ///   - renaming: The key as the detaches rename it, which spells the steps leading
    ///     to the repointing `ref`.
    static func moving(
        _ key: String, ofInstanceOf componentID: String, by moves: [RepointMove],
        renaming: (String) -> String
    ) -> String? {
        let steps = key.split(separator: NodeAddress.separator).map(String.init)
        let matches = moves.compactMap { move in
            move.start(in: steps, ofInstanceOf: componentID).map { (start: $0, move: move) }
        }
        guard let found = matches.min(by: { $0.start < $1.start }) else { return nil }
        guard found.start > 0 else { return found.move.replacementID }
        let separator = String(NodeAddress.separator)
        let all = found.move.alsoRenaming.filter { $0.reach.contains(componentID) }
        var renamed = all.reduce(renaming(key)) { $1.renaming($0) }
            .split(separator: NodeAddress.separator).map(String.init)
        renamed[renamed.count - 1] = found.move.replacementID
        return renamed.joined(separator: separator)
    }
}
