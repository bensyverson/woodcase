//
//  EditableDocument+FormatGuards.swift
//  Woodcase
//

import Foundation

/// Guards for what format 2.26 holds that a write must not reach: a variants set this
/// build does not resolve, and a `reusable` Pen drops.
extension EditableDocument {
    /// The node types Pen drops `reusable` from.
    private static let typesWithoutReusable: Set<PenNode.NodeType> = [.note, .browser]

    /// Refuses a write through a `ref` naming a variants set.
    ///
    /// Until variants are resolved there is nothing to check such a write against, and
    /// the instance draws nothing.
    ///
    /// - Parameter refID: The node written through; anything but such a ref passes.
    /// - Throws: ``EditingError/variantSetUnsupported(refID:setID:)``.
    func refuseWritingThroughVariantSet(_ refID: String) throws {
        guard case let .ref(data)? = nodes[refID]?.kind, isVariantSet(data.ref) else { return }
        throw EditingError.variantSetUnsupported(refID: refID, setID: data.ref)
    }

    /// Refuses a change of a `ref`'s overrides when it names a variants set, or new
    /// overrides on a `ref` as it is pointed at one.
    ///
    /// - Parameters:
    ///   - refID: The ref.
    ///   - kind: The kind it would take.
    /// - Throws: ``EditingError/variantSetUnsupported(refID:setID:)``, for an authored
    ///   write (``WritePolicy/authored``).
    func refuseOverridingVariantSet(_ refID: String, with kind: PenNode.Kind) throws {
        guard _writePolicy == .authored, case let .ref(old)? = nodes[refID]?.kind, case let .ref(new) = kind,
              old.descendants != new.descendants || old.rootOverrides != new.rootOverrides
        else { return }
        try refuseWritingThroughVariantSet(refID)
        let writes = (new.descendants != nil && new.descendants != old.descendants)
            || (new.rootOverrides != nil && new.rootOverrides != old.rootOverrides)
        if writes, isVariantSet(new.ref) {
            throw EditingError.variantSetUnsupported(refID: refID, setID: new.ref)
        }
    }

    /// Whether an id names a variants set, on any page or in an imported library.
    ///
    /// - Parameter id: The id.
    /// - Returns: `true` for a variants set.
    func isVariantSet(_ id: String) -> Bool {
        if let node = nodes[id] {
            return node.isVariantSet
        }
        guard let colon = id.firstIndex(of: ":"), let path = imports?[String(id[..<colon])],
              let library = _readContext.libraries.documents[path]
        else { return false }
        let wanted = String(id[id.index(after: colon)...])
        var pending = library.allPageChildren
        while let node = pending.popLast() {
            if node.id == wanted {
                return node.isVariantSet
            }
            pending += node.kind.inlineChildren
        }
        return false
    }

    /// Refuses a write that would make a note or a browser reusable.
    ///
    /// - Parameters:
    ///   - node: The node as it would be written.
    ///   - current: The node it replaces; a `reusable` it already holds passes.
    /// - Throws: ``EditingError/reusableNotKept(nodeID:type:)``, for an authored write
    ///   (``WritePolicy/authored``).
    func refuseReusablePenDrops(_ node: PenNode, replacing current: PenNode?) throws {
        guard _writePolicy == .authored, let type = node.kind.nodeType, Self.typesWithoutReusable.contains(type),
              let reusable = node.common.reusable, reusable != false, reusable != current?.common.reusable
        else { return }
        throw EditingError.reusableNotKept(nodeID: node.id, type: type.rawValue)
    }

    /// Refuses a subtree about to be written that makes a note or a browser reusable.
    ///
    /// - Parameter subtree: The subtree, at any depth.
    /// - Throws: ``EditingError/reusableNotKept(nodeID:type:)``.
    func refuseReusablePenDrops(in subtree: PenNode) throws {
        var pending = [subtree]
        while let node = pending.popLast() {
            try refuseReusablePenDrops(node, replacing: nodes[node.id])
            pending += node.kind.inlineChildren.reversed()
        }
    }
}
