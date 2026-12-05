//
//  BatchErrorMessage+Properties.swift
//  Woodcase
//

import Foundation

/// How a refusal lists the property paths a node takes.
extension BatchErrorMessage {
    /// How many paths a refusal spells out before pointing at `woodcase schema`.
    ///
    /// A text node takes over forty; listing them all buried the one the caller meant.
    static let listedPropertyLimit = 12

    /// The property paths a node accepts, each backticked so the reader can paste one.
    ///
    /// The paths nearest the one that was refused come first, then the node's own
    /// `kind.*` paths, then the rest, cut at ``listedPropertyLimit`` with the command that
    /// lists them all.
    ///
    /// - Parameters:
    ///   - nodeID: The node.
    ///   - document: The document it is in.
    ///   - key: The path that was refused, to put its near misses first. `nil` for none.
    static func properties(of nodeID: String, in document: EditableDocument, near key: String? = nil) -> String {
        guard let node = document.node(id: nodeID) else { return "nothing: it is not in this document" }
        let all = NodePropertyCodec.paths(for: node)
        let near = key.map { nearMiss($0, on: node).own } ?? []
        let own = all.filter { $0.hasPrefix("kind.") && !near.contains($0) }
        let rest = all.filter { !$0.hasPrefix("kind.") && !near.contains($0) }
        let ordered = near + own + rest
        var listed = ordered.prefix(listedPropertyLimit).map { "`\($0)`" }.joined(separator: ", ")
        if ordered.count > listedPropertyLimit {
            listed += ", and \(ordered.count - listedPropertyLimit) more; "
                + "`woodcase schema \(node.kind.typeName)` lists them all"
        }
        return listed
    }

    /// The suggestion that leads a refusal of a property path, or an empty string.
    ///
    /// When the refused path is nearer a property some *other* node type takes than any
    /// this node takes, the suggestion says so instead of offering the farther path:
    /// `contnet` on a frame is `content` misspelled, a text property, and the frame's
    /// `common.context` two edits away would send the caller to the wrong property.
    ///
    /// - Parameters:
    ///   - key: The path that was refused.
    ///   - nodeID: The node it was written at.
    ///   - document: The document the node is in.
    /// - Returns: `"; did you mean `kind.content`?"`, the sentence about another type's
    ///   property, or `""` when no path is near.
    static func didYouMean(_ key: String, on nodeID: String, in document: EditableDocument) -> String {
        guard let node = document.node(id: nodeID) else { return "" }
        let near = nearMiss(key, on: node)
        if !near.elsewhere.isEmpty {
            let paths = near.elsewhere.map { "`\($0)`" }.joined(separator: " or ")
            let takers = near.elsewhere.flatMap(NodePropertyCodec.types(taking:)).map(\.rawValue)
            var unique: [String] = []
            for name in takers where !unique.contains(name) {
                unique.append(name)
            }
            let owners = unique.isEmpty ? "" : " (\(conjoined(unique)) nodes take it)"
            return "; \(paths) is near it, but a \(node.kind.typeName) has no such property\(owners)"
        }
        guard !near.own.isEmpty else { return "" }
        return "; did you mean \(near.own.map { "`\($0)`" }.joined(separator: " or "))?"
    }

    // MARK: - Private

    /// The paths a refused key was near: on this node, or — only when nearer than any
    /// of this node's — on other node types.
    private static func nearMiss(_ key: String, on node: PenNode) -> (own: [String], elsewhere: [String]) {
        let paths = NodePropertyCodec.paths(for: node)
        let own = NearMiss.nearestPathTier(to: key, among: paths)
        let anywhere = NearMiss.nearestPathTier(to: key, among: Array(NodePropertyCodec.definedPaths))
        let foreign = anywhere.paths.filter { !paths.contains($0) }
        guard anywhere.distance < own.distance, !foreign.isEmpty else {
            return (Array(own.paths.prefix(NearMiss.defaultLimit)), [])
        }
        return ([], Array(foreign.prefix(NearMiss.defaultLimit)))
    }

    /// `a`, `a and b`, `a, b and c`.
    private static func conjoined(_ words: [String]) -> String {
        guard words.count > 1, let last = words.last else { return words.first ?? "" }
        return words.dropLast().joined(separator: ", ") + " and " + last
    }
}
