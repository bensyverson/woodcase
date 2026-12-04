//
//  EditableDocument+OverrideVariantGuards.swift
//  Woodcase
//

import Foundation

/// A `variant` request an instance writes below its own: in a `descendants` entry that
/// patches a nested instance, or on an instance inside slot content it fills.
struct OverrideVariantAsk: Hashable {
    /// The node the request is on: the nested instance's id, or the filling node's.
    var nodeID: String

    /// The key of the nested instance it patches, for a `descendants` entry; `nil` in slot
    /// content, whose filling node a duplicate re-ids.
    var nested: String?

    /// The component it names.
    var ref: String

    /// The axis values it asks.
    var variant: [String: String]

    /// The request as a ``CarriedHoldings/Ask``.
    var held: CarriedHoldings.Ask {
        CarriedHoldings.Ask(nested: nested, ref: ref, variant: variant)
    }
}

extension EditableDocument {
    /// Every non-empty variant request in an instance's overrides, in key order.
    ///
    /// An entry asks of the component its own `ref` names, else of the nested instance it
    /// patches; one that patches no instance, or none the document holds, asks nothing a
    /// reader can judge.
    ///
    /// - Parameters:
    ///   - data: The instance.
    ///   - ownerID: Its id, to read keys through the instance's own injected content; `nil`
    ///     for one not yet in the document.
    ///   - written: Nodes about to be written, by id, which a key may name when the
    ///     document does not hold its component yet.
    /// - Returns: The requests.
    func overrideVariantAsks(
        of data: PenNode.RefData, ownerID: String?, written: [String: PenNode] = [:]
    ) -> [OverrideVariantAsk] {
        var found: [OverrideVariantAsk] = []
        for key in (data.descendants ?? [:]).keys.sorted() {
            asks(
                inOverride: data.descendants?[key]?.properties ?? [:], key: key, ownerID: ownerID,
                written: written, into: &found
            )
        }
        return found
    }

    /// Refuses the variant requests an instance newly writes in its overrides.
    ///
    /// - Parameters:
    ///   - data: The instance as it would be written.
    ///   - ownerID: Its id, when the document holds it.
    ///   - exempt: Requests that are not new: the instance's own today, or a carried
    ///     subtree's holdings.
    ///   - written: Nodes about to be written, by id.
    ///   - index: The variants sets among `written`.
    /// - Throws: ``EditingError/variantWriteRefused(nodeID:reason:)``.
    func refuseOverrideVariants(
        of data: PenNode.RefData, ownerID: String?, exempt: @autoclosure () -> Set<CarriedHoldings.Ask>,
        written: [String: PenNode], index: ComponentVariantIndex
    ) throws {
        for ask in overrideVariantAsks(of: data, ownerID: ownerID, written: written) where !exempt().contains(ask.held) {
            if let reason = refusal(of: ask.variant, on: ask.ref, written: written, index: index) {
                throw EditingError.variantWriteRefused(nodeID: ask.nodeID, reason: reason)
            }
        }
    }

    /// Refuses the variant an override of one nested instance newly says, or one inside
    /// slot content it writes. A request the instance already holds passes.
    ///
    /// - Parameter op: The override about to be applied.
    /// - Throws: ``EditingError/variantWriteRefused(nodeID:reason:)``.
    func refuseVariantOverride(_ op: EditOperation.OverrideDescendant) throws {
        guard _writePolicy == .authored, case let .ref(current)? = nodes[op.refNodeID]?.kind else { return }
        let said = PenNode.RefData(
            ref: current.ref, descendants: [op.descendantID: PenDescendantOverride(properties: op.properties)]
        )
        var exempt = Set(overrideVariantAsks(of: current, ownerID: op.refNodeID).map(\.held))
        if op.origin == .carried {
            // A copy of slot content types nothing new: what the file already asks passes,
            // judged as a carried insert judges it.
            let holdings = CarriedHoldings(of: self)
            exempt.formUnion(holdings.overrideAsks)
            exempt.formUnion(holdings.askedVariants)
        }
        try refuseOverrideVariants(
            of: said, ownerID: op.refNodeID, exempt: exempt, written: [:], index: .empty
        )
    }

    // MARK: - Reading

    private func asks(
        inOverride properties: [String: AnyCodable], key: String, ownerID: String?, written: [String: PenNode],
        into found: inout [OverrideVariantAsk]
    ) {
        let last = key.split(separator: NodeAddress.separator).last.map(String.init) ?? key
        if let variant = Self.axisValues(properties[Self.variantKey]), !variant.isEmpty,
           let target = overrideTarget(properties, key: key, ownerID: ownerID, written: written)
        {
            found.append(OverrideVariantAsk(nodeID: last, nested: key, ref: target, variant: variant))
        }
        if case let .array(content)? = properties[SlotJSON.childrenKey] {
            for node in content {
                asks(inNode: node, ownerID: ownerID, written: written, into: &found)
            }
        }
    }

    private func asks(
        inNode value: AnyCodable, ownerID: String?, written: [String: PenNode], into found: inout [OverrideVariantAsk]
    ) {
        guard case let .dictionary(node) = value else { return }
        if SlotJSON.isRef(node), case let .string(ref)? = node[PenNodePatcher.refKey],
           let variant = Self.axisValues(node[Self.variantKey]), !variant.isEmpty
        {
            found.append(OverrideVariantAsk(nodeID: SlotJSON.id(of: value) ?? ref, nested: nil, ref: ref, variant: variant))
        }
        if case let .dictionary(entries)? = node[SlotJSON.descendantsKey] {
            for key in entries.keys.sorted() {
                guard case let .dictionary(entry)? = entries[key] else { continue }
                asks(inOverride: entry, key: key, ownerID: nil, written: written, into: &found)
            }
        }
        if case let .array(content)? = node[SlotJSON.childrenKey] {
            for child in content {
                asks(inNode: child, ownerID: ownerID, written: written, into: &found)
            }
        }
    }

    /// The component a `variant` in an override entry is asked of.
    private func overrideTarget(
        _ properties: [String: AnyCodable], key: String, ownerID: String?, written: [String: PenNode]
    ) -> String? {
        if case let .string(ref)? = properties[PenNodePatcher.refKey] {
            return ref
        }
        let patched = ownerID.flatMap { node(ofInstance: $0, descendantKey: key) } ?? definitionNode(forDescendantKey: key)
            ?? key.split(separator: NodeAddress.separator).last.flatMap { written[String($0)] }
        guard case let .ref(data)? = patched?.kind else { return nil }
        return data.ref
    }

    private static let variantKey = "variant"

    /// A `variant` value as axis values, or `nil` for anything else.
    private static func axisValues(_ value: AnyCodable?) -> [String: String]? {
        guard case let .dictionary(map)? = value else { return nil }
        var values: [String: String] = [:]
        for (axis, value) in map {
            guard case let .string(text) = value else { return nil }
            values[axis] = text
        }
        return values
    }
}
