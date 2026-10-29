//
//  CRDTDocument+ChildListDeclarations.swift
//  Woodcase
//

import Foundation

/// Whether a container with no children declares an empty child list — `"children": []`
/// or no key — as replicated state.
///
/// The file keeps the difference, so every replica must agree on it. It is one
/// last-writer-wins register per container (``childListDeclarations``), written by every
/// operation that can change it: a create writes its own node's declaration and declares
/// the parent it lands in, a tree move declares the parent it names (an arrival declares
/// a list, as it does in the flat store, whether or not the move wins), and a
/// ``CRDTOperation/DeclareChildren`` writes either value. A container's children never
/// write it on leaving: an emptied list keeps whatever the register holds. So the
/// declaration is a function of the operations a replica has seen, not of the order
/// they arrived in. See <doc:CRDTArchitecture#Declared-Child-Lists>.
extension CRDTDocument {
    /// The declaration a container's register holds, or `nil` for a container no
    /// operation has declared or undeclared — which keeps the one it came with.
    ///
    /// - Parameter nodeID: The container's id.
    /// - Returns: The register's value.
    func childListDeclaration(of nodeID: String) -> EditOperation.UpdateKind.EmptyChildren? {
        childListDeclarations[nodeID]?.value
    }

    /// Writes a container's register, keeping the newer write.
    ///
    /// - Parameters:
    ///   - declaration: The value written.
    ///   - nodeID: The container's id.
    ///   - timestamp: The writing operation's timestamp.
    /// - Returns: The flat-store mutation that carries the write, or `nil` when an
    ///   equal or newer write already holds the register.
    @discardableResult
    func recordChildListDeclaration(
        _ declaration: EditOperation.UpdateKind.EmptyChildren,
        of nodeID: String,
        at timestamp: Timestamp
    ) -> DocumentMutation? {
        if childListDeclarations[nodeID] == nil {
            childListDeclarations[nodeID] = LWWRegister(value: declaration, timestamp: timestamp)
        } else if childListDeclarations[nodeID]?.set(declaration, at: timestamp) != true {
            return nil
        }
        return .declareChildren(nodeID: nodeID, emptyChildren: declaration)
    }

    /// The declaration a created node's payload carries: `nil` for a kind that holds no
    /// children, otherwise whether it declares a list.
    ///
    /// - Parameter kind: The created node's kind, as the operation carries it.
    /// - Returns: The declaration to record for the node.
    static func childListDeclaration(carriedBy kind: PenNode.Kind) -> EditOperation.UpdateKind.EmptyChildren? {
        guard kind.canHaveChildren else { return nil }
        return kind.declaredChildIDs == nil ? .absent : .declared
    }

    /// Records the declarations a create writes — its own node's and its parent's — and
    /// returns their flat-store mutations, newest-wins.
    ///
    /// - Parameters:
    ///   - node: The created node, as the operation carries it.
    ///   - parentID: The parent it is created under, or `nil` at the root.
    ///   - timestamp: The create's timestamp.
    /// - Returns: The mutations of the writes the registers took.
    @discardableResult
    func recordCreateDeclarations(of node: PenNode, under parentID: String?, at timestamp: Timestamp) -> [DocumentMutation] {
        var mutations: [DocumentMutation] = []
        if let own = Self.childListDeclaration(carriedBy: node.kind),
           let mutation = recordChildListDeclaration(own, of: node.id, at: timestamp)
        {
            mutations.append(mutation)
        }
        if let parentID, let mutation = recordChildListDeclaration(.declared, of: parentID, at: timestamp) {
            mutations.append(mutation)
        }
        return mutations
    }

    /// Emits a ``CRDTOperation/DeclareChildren`` for an `updateKind` that changes the
    /// declaration of a container holding no children: its
    /// ``EditOperation/UpdateKind/emptyChildren``, or a retype to a leaf, which drops a
    /// declared list (sent before the retype, while the node is still a container).
    ///
    /// - Parameters:
    ///   - op: The local `updateKind`.
    ///   - document: The flat store, before the edit.
    /// - Returns: The operation, or none when the declaration does not change.
    func processLocalDeclareChildren(_ op: EditOperation.UpdateKind, document: EditableDocument) -> [CRDTOperation] {
        guard (document.children[op.nodeID] ?? []).isEmpty else { return [] }
        let declaration: EditOperation.UpdateKind.EmptyChildren
        if op.kind.canHaveChildren, let requested = op.emptyChildren {
            declaration = requested
        } else if !op.kind.canHaveChildren, document.children[op.nodeID] != nil {
            declaration = .absent
        } else {
            return []
        }
        let crdtOp = makeOp(.declareChildren(CRDTOperation.DeclareChildren(
            nodeID: op.nodeID, emptyChildren: declaration
        )))
        recordChildListDeclaration(declaration, of: op.nodeID, at: crdtOp.id)
        return [crdtOp]
    }

    /// Applies a remote ``CRDTOperation/DeclareChildren``: the register takes it if it
    /// is newer, whether or not the container is alive, so every replica holds the same
    /// register.
    ///
    /// - Parameters:
    ///   - p: The operation's parameters.
    ///   - timestamp: The operation's timestamp.
    ///   - document: The flat store.
    /// - Returns: The flat-store mutation, or `nil` when the write was stale or the
    ///   container is not in the flat store.
    func processRemoteDeclareChildren(
        _ p: CRDTOperation.DeclareChildren, timestamp: Timestamp, document: EditableDocument
    ) -> [DocumentMutation]? {
        guard let mutation = recordChildListDeclaration(p.emptyChildren, of: p.nodeID, at: timestamp),
              document.nodes[p.nodeID] != nil
        else { return nil }
        return [mutation]
    }

    /// Whether a declaration mutation names a container the flat store holds — the only
    /// kind it can change.
    ///
    /// - Parameters:
    ///   - mutation: A mutation from ``recordChildListDeclaration(_:of:at:)``.
    ///   - document: The flat store.
    /// - Returns: `false` for a declaration of an absent node or a leaf.
    static func reachesContainer(_ mutation: DocumentMutation, in document: EditableDocument) -> Bool {
        guard case let .declareChildren(nodeID, _) = mutation else { return true }
        return document.nodes[nodeID]?.kind.canHaveChildren == true
    }
}
