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
        distance(Array(first.lowercased()), Array(second.lowercased()), limit: .max)
    }

    /// The edit distance between two lowercased words, or `limit + 1` once it is known to
    /// exceed `limit`.
    ///
    /// Only the diagonal band `limit` wide is computed, so a long typed word costs
    /// `O(length * limit)` against each candidate, and a candidate whose length differs by
    /// more than `limit` costs nothing. A near miss runs on every refused address, over
    /// every name in the document, so a pasted paragraph must not make it quadratic.
    static func distance(_ a: [Character], _ b: [Character], limit: Int) -> Int {
        if a.count == 0 || b.count == 0 {
            return a.count + b.count
        }
        guard abs(a.count - b.count) <= limit else { return limit + 1 }
        let band = min(limit, max(a.count, b.count))
        let outside = Int.max / 2
        var older = [Int](repeating: outside, count: b.count + 2)
        var previous = [Int](repeating: outside, count: b.count + 2)
        var current = [Int](repeating: outside, count: b.count + 2)
        for j in 0 ... min(b.count, band) {
            previous[j] = j
        }
        for i in 1 ... a.count {
            let low = max(1, i - band)
            let high = min(b.count, i + band)
            current[low - 1] = low == 1 ? i : outside
            current[high + 1] = outside
            if low > high {
                return limit + 1
            }
            for j in low ... high {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    current[j] = min(current[j], older[j - 2] + 1)
                }
            }
            (older, previous, current) = (previous, current, older)
        }
        let result = previous[b.count]
        return result > limit ? limit + 1 : result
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
    /// Only the nearest tier is returned: a name one edit away is the answer, and the
    /// names two edits away beside it are noise that reads as a second opinion
    /// (`S1Title` is `S1 Title`, not every node named `Title`). When nothing is within
    /// the threshold, a word of at least ``prefixLength`` characters that begins exactly
    /// one candidate is answered with it, because a short word cut off (`warn` for
    /// `warning`) is as real a slip as a swapped letter and no edit distance reaches it.
    ///
    /// - Parameters:
    ///   - word: What was typed.
    ///   - candidates: What would have been accepted.
    ///   - limit: The most to return.
    /// - Returns: The candidates tied for nearest within ``threshold(forLength:)`` of
    ///   `word`, alphabetical, without duplicates; else the one candidate `word` is a
    ///   prefix of; else nothing. A candidate spelled exactly as `word` is not a miss and
    ///   is left out.
    public static func nearest(to word: String, among candidates: [String], limit: Int = defaultLimit) -> [String] {
        let typed = Array(word.lowercased())
        let allowed = min(threshold(forLength: typed.count), typed.count - 1)
        let scored = Set(candidates).compactMap { candidate -> (String, Int)? in
            guard candidate != word else { return nil }
            let gap = distance(typed, Array(candidate.lowercased()), limit: allowed)
            return gap <= allowed ? (candidate, gap) : nil
        }
        guard let best = scored.map(\.1).min() else {
            return uniquePrefixMatch(of: word, among: candidates).map { [$0] } ?? []
        }
        let tier = scored.filter { $0.1 == best }.map(\.0).sorted()
        return Array(tier.prefix(limit))
    }

    /// The fewest characters a word needs before being a prefix of one candidate counts
    /// as a near miss; shorter, and `re` would be offered `rename`.
    public static let prefixLength = 3

    /// The one candidate a word begins, ignoring case, or `nil` when it begins none, or
    /// several, or is shorter than ``prefixLength``.
    private static func uniquePrefixMatch(of word: String, among candidates: [String]) -> String? {
        guard word.count >= prefixLength else { return nil }
        let typed = word.lowercased()
        let matches = Set(candidates.filter { $0 != word && $0.lowercased().hasPrefix(typed) })
        return matches.count == 1 ? matches.first : nil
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
        let tier = nearestPathTier(to: path, among: paths)
        return Array(tier.paths.prefix(limit))
    }

    /// The nearest tier of property paths and how far it is, for a caller that has to
    /// weigh one list of paths against another.
    ///
    /// - Parameters:
    ///   - path: What was typed.
    ///   - paths: The paths to read it against.
    /// - Returns: The paths tied for nearest, alphabetical, and their distance; no paths
    ///   and a distance of `Int.max` when none is near, or `path` is itself one of them.
    static func nearestPathTier(to path: String, among paths: [String]) -> (paths: [String], distance: Int) {
        guard !paths.contains(path) else { return ([], .max) }
        let typed = Array(path.lowercased())
        let leaf = Array(lastSegment(of: path).lowercased())
        let whole = min(threshold(forLength: typed.count), typed.count - 1)
        let tail = min(threshold(forLength: leaf.count), leaf.count - 1)
        let scored = Set(paths).compactMap { candidate -> (String, Int)? in
            let full = distance(typed, Array(candidate.lowercased()), limit: whole)
            let partial = distance(leaf, Array(lastSegment(of: candidate).lowercased()), limit: tail)
            let best = min(full <= whole ? full : .max, partial <= tail ? partial : .max)
            return best == .max ? nil : (candidate, best)
        }
        guard let best = scored.map(\.1).min() else { return ([], .max) }
        return (scored.filter { $0.1 == best }.map(\.0).sorted(), best)
    }

    /// The text after the last dot, or the whole path when it has none.
    private static func lastSegment(of path: String) -> String {
        path.split(separator: ".", omittingEmptySubsequences: false).last.map(String.init) ?? path
    }
}
