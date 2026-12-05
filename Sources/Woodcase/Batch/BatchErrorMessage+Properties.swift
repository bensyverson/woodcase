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
        let near = key.map { NearMiss.nearestPaths(to: $0, among: all) } ?? []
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
    /// - Parameters:
    ///   - key: The path that was refused.
    ///   - nodeID: The node it was written at.
    ///   - document: The document the node is in.
    /// - Returns: `"; did you mean `kind.content`?"`, or `""` when no path is near.
    static func didYouMean(_ key: String, on nodeID: String, in document: EditableDocument) -> String {
        guard let node = document.node(id: nodeID) else { return "" }
        let near = NearMiss.nearestPaths(to: key, among: NodePropertyCodec.paths(for: node))
        guard !near.isEmpty else { return "" }
        return "; did you mean \(near.map { "`\($0)`" }.joined(separator: " or "))?"
    }
}
