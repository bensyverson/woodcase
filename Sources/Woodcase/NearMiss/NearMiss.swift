//
//  NearMiss.swift
//  Woodcase
//

import Foundation

/// The one answer to "did you mean…?", shared by every refusal that can name a typo.
///
/// A node path, a property path, a subcommand and an enumerated value all fail the same
/// way — the caller was a keystroke or two away — and all want the same remedy: lead
/// with the near candidate, keep the full list for after. One edit distance and one
/// threshold keep them agreeing about what "near" is.
///
/// The distance is the optimal-string-alignment form of Damerau-Levenshtein: an
/// insertion, a deletion, a substitution or a swap of two neighbors is one edit, which
/// is the shape of a real typo (`contnet`). It ignores case.
public enum NearMiss {
    /// The most candidates ``nearest(to:among:limit:)`` returns unless asked for more.
    public static let defaultLimit = 3

    /// The edit distance between two words, ignoring case.
    ///
    /// - Parameters:
    ///   - first: One word.
    ///   - second: The other.
    /// - Returns: The fewest insertions, deletions, substitutions and neighbor swaps
    ///   that turn one into the other, counted in characters.
    public static func distance(_ first: String, _ second: String) -> Int {
        let a = Array(first.lowercased())
        let b = Array(second.lowercased())
        if a.isEmpty {
            return b.count
        }
        if b.isEmpty {
            return a.count
        }

        var older = [Int](repeating: 0, count: b.count + 1)
        var previous = Array(0 ... b.count)
        for i in 1 ... a.count {
            var current = [i] + [Int](repeating: 0, count: b.count)
            for j in 1 ... b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    current[j] = min(current[j], older[j - 2] + 1)
                }
            }
            older = previous
            previous = current
        }
        return previous[b.count]
    }

    /// How many edits away still counts as a near miss for a word of this length.
    ///
    /// One for a short word; a third of the length beyond that, never more than three,
    /// so a long name forgives a longer slip but a stranger is not matched to it. The
    /// matchers also never allow a distance as large as the word itself, so `ls` is
    /// never told it meant `rm`.
    ///
    /// - Parameter length: The length of the word as typed.
    /// - Returns: The largest distance that is still near.
    public static func threshold(forLength length: Int) -> Int {
        min(3, max(1, length / 3))
    }

    /// The candidates a typo is probably one of.
    ///
    /// - Parameters:
    ///   - word: What was typed.
    ///   - candidates: What would have been accepted.
    ///   - limit: The most to return.
    /// - Returns: Candidates within ``threshold(forLength:)`` of `word`, nearest first,
    ///   ties alphabetical, without duplicates. A candidate spelled exactly as `word`
    ///   is not a miss and is left out.
    public static func nearest(to word: String, among candidates: [String], limit: Int = defaultLimit) -> [String] {
        let allowed = min(threshold(forLength: word.count), word.count - 1)
        let scored = Set(candidates).compactMap { candidate -> (String, Int)? in
            guard candidate != word else { return nil }
            let gap = distance(word, candidate)
            return gap <= allowed ? (candidate, gap) : nil
        }
        return scored
            .sorted { ($0.1, $0.0) < ($1.1, $1.0) }
            .prefix(limit)
            .map(\.0)
    }

    /// The property paths a mistyped path was probably one of.
    ///
    /// A path is compared whole (`kind.contnet` to `kind.content`) and by its last
    /// segment (`content` to `kind.content`), because an agent who knows the leaf name
    /// often leaves off the group. Whichever reading is nearer scores the candidate.
    ///
    /// - Parameters:
    ///   - path: What was typed.
    ///   - paths: The paths that would have been accepted.
    ///   - limit: The most to return.
    /// - Returns: The candidates tied for nearest, alphabetical; a path that is itself
    ///   accepted is not offered back. Only the best tier is returned, because matching
    ///   by last segment is generous and a second-best reading would be noise.
    public static func nearestPaths(to path: String, among paths: [String], limit: Int = defaultLimit) -> [String] {
        guard !paths.contains(path) else { return [] }
        let leaf = lastSegment(of: path)
        let whole = min(threshold(forLength: path.count), path.count - 1)
        let tail = min(threshold(forLength: leaf.count), leaf.count - 1)
        let scored = Set(paths).compactMap { candidate -> (String, Int)? in
            let full = distance(path, candidate)
            let partial = distance(leaf, lastSegment(of: candidate))
            let best = min(full <= whole ? full : .max, partial <= tail ? partial : .max)
            return best == .max ? nil : (candidate, best)
        }
        let best = scored.map(\.1).min()
        return scored
            .filter { $0.1 == best }
            .sorted { $0.0 < $1.0 }
            .prefix(limit)
            .map(\.0)
    }

    /// The text after the last dot, or the whole path when it has none.
    private static func lastSegment(of path: String) -> String {
        path.split(separator: ".", omittingEmptySubsequences: false).last.map(String.init) ?? path
    }
}
