//
//  DocumentMutation.swift
//  Woodcase
//

import Foundation

/// An atomic mutation to apply to ``EditableDocument``'s flat store.
///
/// ``CRDTDocument/processRemote(operation:document:)`` returns an array of
/// these mutations, which the ``EditableDocument`` applies to update its
/// observable state.
public enum DocumentMutation: Friendly {
    /// Set or replace a node in the flat store.
    case setNode(PenNode)
    /// Remove a node from the flat store.
    case removeNode(nodeID: String)
    /// Set the children list of a parent node or the boards of a page.
    case setChildren(parentID: String?, childIDs: [String])
    /// Set the parent of a node: a node, a page for a board, or `nil` for a node
    /// awaiting the reconciliation's placement.
    case setParent(nodeID: String, parentID: String?)
    /// Remove the parent entry for a node.
    case removeParent(nodeID: String)
    /// Set a variable.
    case setVariable(name: String, variable: PenVariable)
    /// Remove a variable.
    case removeVariable(name: String)
    /// Set an import.
    case setImport(alias: String, path: String)
    /// Remove an import.
    case removeImport(alias: String)
    /// Set a theme axis.
    case setThemeAxis(name: String, options: [String])
    /// Remove a theme axis.
    case removeThemeAxis(name: String)
    /// Set one of the document root's own properties (``DocumentPropertyCodec`` key and
    /// value; ``AnyCodable/null`` removes it).
    case setDocumentProperty(key: String, value: AnyCodable)
    /// Set whether a container declares its child list while it holds no children; a
    /// container that holds children, or a leaf, is left as it is.
    case declareChildren(nodeID: String, emptyChildren: EditOperation.UpdateKind.EmptyChildren)
    /// Rebuild the page list from the replica: its pages, their order and headers.
    case settlePages
    /// Place again every node the replicated tree puts under a node that holds none of
    /// them, since where it stands decides the page they settle on.
    case unsettle(nodeID: String)
}
