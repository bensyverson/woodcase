//
//  NodePropertyCodec+NaturalOverrides.swift
//  Woodcase
//

import Foundation

/// Where an instance override of a Woodcase-owned key is stored: in the override's own
/// `metadata.woodcase`, never under the raw key (rule 6; Ben's ruling, 2026-10-20).
///
/// A caller — or a file, or a raw operation — may name the key the way `override` names any
/// other, `blendMode=…` or `kind.blendMode=…`; a dash a file writes is format 2.26's own
/// `strokeDash`, which a file write spells again (``PenDocument/spellingStrokeDashes()``).
/// This is the one place that turns those into the override's `metadata`, laid over what
/// the entry already keeps there, so the planner, ``EditOperation/normalized(in:)``, the document's apply, the
/// CRDT and decoding all store the same thing. The entry's `metadata` is then one whole value,
/// so undo restores it exactly, and expansion lays it over the component node's key by key
/// (``PenMetadata/overlaying(_:onto:)``).
public extension NodePropertyCodec {
    /// An override entry's writes with every Woodcase-owned key moved into its `metadata`.
    ///
    /// The spreads the entry's effects name move there too, as its own `shadowSpread`
    /// (`splittingOverrideSpreads(_:nodeID:)`).
    ///
    /// - Parameters:
    ///   - properties: The keys the write assigns, raw or as natural paths.
    ///   - unset: The keys the write removes, raw or as natural paths.
    ///   - existing: The override entry as it stands, whose `metadata` the keys join.
    ///   - nullDash: What a `null` dash means: an entry draws it solid, as the file's `[]`;
    ///     content that holds its own dash loses it.
    /// - Returns: The same write with no Woodcase-owned key left outside `metadata`: a
    ///   `metadata` value holding the entry's keys laid over its current ones, or `metadata`
    ///   unset when nothing is left in it. A whole-node replacement (one with a `type`) is
    ///   returned as given, but for the dashes it writes natively; its node is decoded
    ///   whole. The nodes a `children` value writes are read the same way.
    static func foldingNaturalOverrideKeys(
        _ properties: [String: AnyCodable],
        unset: [String] = [],
        onto existing: [String: AnyCodable] = [:],
        nullDash: NullDash = .drawsSolid
    ) -> (properties: [String: AnyCodable], unset: [String]) {
        guard properties[PenDescendantOverride.typeKey] == nil else {
            return (PenStrokeDash.stored(inNode: properties), unset)
        }
        let properties = PenStrokeDash.stored(inChildrenOf: properties)
        // A spread its effects name is one more key of the override's metadata; a bad one is
        // refused by the planner before this (`splittingOverrideSpreads`), and kept here.
        let spreads: (properties: [String: AnyCodable], shadowSpread: AnyCodable?) =
            (try? splittingOverrideSpreads(properties, nodeID: "")) ?? (properties, nil)
        let written = spreads.properties
        var writes = written.compactMap { name, value in naturalOverrideKey(name).map { ($0, value) } }
        if let shadowSpread = spreads.shadowSpread {
            writes.append((.shadowSpread, shadowSpread))
        }
        let removals = unset.compactMap(naturalOverrideKey)
        guard !writes.isEmpty || !removals.isEmpty else {
            // A whole metadata write may still hold a `null` dash, which clears.
            let cleared = nullDash == .drawsSolid ? PenStrokeDash.canonicalizingNull(written, clears: true) : written
            return (cleared, unset)
        }

        let metadataKey = rawKey(for: metadataPath)
        var metadata: [String: AnyCodable] = switch written[metadataKey] ?? existing[metadataKey] {
        case let .dictionary(object)?: object
        default: [:]
        }
        var keys: [String: AnyCodable] = if case let .dictionary(object)? = metadata[PenMetadata.woodcaseNamespace] {
            object
        } else {
            [:]
        }
        for (key, value) in writes {
            // A native dash beside a metadata one in the same write hides it.
            if key == .strokeDash, case let .dictionary(own)? = written[metadataKey] {
                PenStrokeDash.keepShadowed(in: &keys, own: own, under: value)
            }
            // A null is kept: it clears the key on this instance. The file has no null
            // dash, and writes one that clears as the empty, solid list.
            keys[key.rawValue] = key == .strokeDash && value == .null && nullDash == .drawsSolid ? .array([]) : value
        }
        for key in removals {
            keys.removeValue(forKey: key.rawValue)
        }
        if keys.isEmpty {
            metadata.removeValue(forKey: PenMetadata.woodcaseNamespace)
        } else {
            metadata[PenMetadata.woodcaseNamespace] = .dictionary(keys)
        }

        var folded = written.filter { name, _ in naturalOverrideKey(name) == nil }
        var remaining = unset.filter { naturalOverrideKey($0) == nil }
        let typeOnly = metadata.keys.allSatisfy { $0 == "type" }
            && (metadata["type"] == nil || metadata["type"] == .string(PenMetadata.woodcaseType))
        if typeOnly {
            folded.removeValue(forKey: metadataKey)
            if existing[metadataKey] != nil, !remaining.contains(metadataKey) {
                remaining.append(metadataKey)
            }
        } else {
            if metadata["type"] == nil {
                metadata["type"] = .string(PenMetadata.woodcaseType)
            }
            folded[metadataKey] = .dictionary(metadata)
            remaining.removeAll { $0 == metadataKey }
        }
        if nullDash == .drawsSolid {
            folded = PenStrokeDash.canonicalizingNull(folded, clears: true)
        }
        return (folded, remaining)
    }

    /// Whether a write or removal names a Woodcase-owned key an override stores in its
    /// metadata, by its raw field (`blendMode`) or its natural path (`kind.blendMode`).
    static func naturalOverrideKey(_ name: String) -> PenMetadata.WoodcaseKey? {
        PenMetadata.WoodcaseKey(naturalField: name) ?? PenMetadata.WoodcaseKey(naturalPath: name)
    }

    /// What a `null` dash in an override's write means.
    enum NullDash: Friendly {
        /// The override draws the instance's stroke solid.
        case drawsSolid
        /// The write removes the dash the node holds.
        case removes
    }
}
