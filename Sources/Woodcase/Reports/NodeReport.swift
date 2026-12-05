//
//  NodeReport.swift
//  Woodcase
//

import Foundation

/// The `--json` shape of `woodcase get`: one node, its node revision, and the document's.
///
/// The node revision is the token a later write quotes back, so the two travel together —
/// a reader that had to make a second call for it would be reasoning about a node it
/// could not safely change. It is ``EditableDocument/revision(of:)`` for the node the
/// address names; for an address *inside* a component instance it is the revision of
/// the instance's `ref` node, because that is where an override to this target is
/// written. The document revision beside it is the whole file's, and moves under any
/// write; it is what `--guard` pins.
///
/// This is the one struct both the producer and any consumer decode, so the wire
/// shape cannot drift. ``TreeReport`` is its sibling for `woodcase tree`.
public struct NodeReport: Friendly {
    /// Creates a report.
    ///
    /// - Parameters:
    ///   - nodeRevision: The node revision a write must quote.
    ///   - documentRevision: The document revision the node was read at.
    ///   - node: The node, as `.pen` JSON.
    ///   - props: The parameters the node publishes, or `nil` when it publishes none.
    ///   - properties: The Woodcase-owned values at their natural paths, or `nil` for none.
    public init(
        nodeRevision: String, documentRevision: String, node: PenNode, props: [ComponentParameter]? = nil,
        properties: [String: AnyCodable]? = nil
    ) {
        self.nodeRevision = nodeRevision
        self.documentRevision = documentRevision
        self.node = node
        self.props = props
        self.properties = properties
    }

    /// The node revision a write must quote back on `--rev`.
    public let nodeRevision: String

    /// The document revision the node was read at.
    public let documentRevision: String

    /// The node itself.
    public let node: PenNode

    /// The parameters the node publishes in `codegen.props`, resolved to the
    /// descendant and property each one writes — omitted entirely for a node that
    /// publishes none, so a consumer branches on presence rather than on an empty list.
    public let props: [ComponentParameter]?

    /// The Woodcase-owned values the node sets, at their natural paths — `kind.strokeDash`,
    /// `common.locked` — which the node JSON keeps in `metadata.woodcase`; omitted for a
    /// node that sets none (``NodePropertyCodec/naturalValues(of:)``).
    public let properties: [String: AnyCodable]?
}
