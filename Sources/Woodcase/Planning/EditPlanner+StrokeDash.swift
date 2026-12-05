//
//  EditPlanner+StrokeDash.swift
//  Woodcase
//

import Foundation

/// Holding a write to a stroke's dash to what every target can draw.
///
/// A dash is at most ``PenStrokeDash/maximumLengths`` non-negative lengths, not all zero
/// (``PenStrokeDash``). Pen has no dash offset, so a write of it, by `kind.strokeDashOffset` or its storage path, is
/// refused (``refuseRetiredDashOffset(in:stored:address:)``). A dash on a per-side stroke is
/// allowed: Pen cuts each side's band by the same fitted dashes (leaf jCIsgI retired the
/// 2026-10-14 refusal). An empty dash is solid, and allowed anywhere. Only what the write changes is judged, as everywhere else: a file that
/// already holds one is told by lint (`stroke-dash-ignored`), not refused.
extension EditPlanner {
    /// Refuses a write that leaves a node with a dash no target can draw.
    ///
    /// - Parameters:
    ///   - props: The write, deep metadata keys already folded onto `common.metadata`.
    ///   - node: The node written, for the values it holds now.
    ///   - address: The address as written, for the refusal.
    /// - Throws: ``EditRefusal`` with ``EditRefusal/Code/invalidForm`` or
    ///   ``EditRefusal/Code/outOfRange``.
    static func checkStrokeDash(_ props: [String: AnyCodable], on node: PenNode, address: String) throws {
        let current = node.common.metadata
        // A write that empties the metadata folds to `null`: the node then holds none.
        let written: PenMetadata? = switch props[NodePropertyCodec.metadataPath] {
        case let .dictionary(object)?: PenMetadata(object: object)
        case .null?: PenMetadata(object: [:])
        default: nil
        }
        let dashPath = PenMetadata.WoodcaseKey.strokeDash.propertyPath

        let newDash = changed(.strokeDash, in: written, from: current)
        if let newDash, let problem = PenStrokeDash.problem(in: newDash) {
            throw EditRefusal(
                code: problem == .notNumbers ? .invalidForm : .outOfRange,
                address: address, property: dashPath, expected: PenStrokeDash.writtenForm,
                suggestion: "\(dashPath)=[8, 4]",
                message: "\(address)'s \(dashPath) \(PenPostIt.json(newDash)) \(problem.reason)."
            )
        }
    }

    /// The natural path Woodcase once offered for a dash's phase.
    static let retiredDashOffsetPath = "kind.strokeDashOffset"

    /// The path the retired key is stored at.
    static let retiredDashOffsetStoragePath = "common.metadata.woodcase.strokeDashOffset"

    /// Refuses a write of the retired dash offset, by `kind.strokeDashOffset` or by where it
    /// is stored: Pen's schema has no dash offset, so no target draws one. A file that
    /// holds the key keeps it, and writing `null` at its storage path removes it.
    ///
    /// The storage path is refused as a path, as the `woodcase` object holding it, or as
    /// the `metadata` object holding that, whether the write is a `set` or an `override`
    /// (written by path or by raw key). A `null` value only removes the key, and a value equal
    /// to the one already stored changes nothing, so both pass: a whole-metadata write that
    /// carries a file's held offset back is a round trip, not a new offset.
    ///
    /// - Parameters:
    ///   - properties: The write as the caller spelled it.
    ///   - stored: The offset the node already stores, if any.
    ///   - address: The address as written, for the refusal.
    /// - Throws: ``EditRefusal`` with ``EditRefusal/Code/unknownProperty``.
    static func refuseRetiredDashOffset(
        in properties: [String: AnyCodable], stored: AnyCodable?, address: String
    ) throws {
        let kindKey = NodePropertyCodec.rawKey(for: retiredDashOffsetPath)
        let storageKey = NodePropertyCodec.rawKey(for: retiredDashOffsetStoragePath)
        let woodcaseKey = String(storageKey.dropLast(".strokeDashOffset".count))
        let metadataKey = String(woodcaseKey.dropLast(".woodcase".count))
        let namespace = PenMetadata.woodcaseNamespace

        func changesOffset(_ value: AnyCodable, below path: [String]) -> Bool {
            var current = value
            for step in path {
                guard case let .dictionary(object) = current, let next = object[step] else { return false }
                current = next
            }
            return current != .null && current != stored
        }

        for (path, value) in properties {
            let key = NodePropertyCodec.rawKey(for: path)
            let written = switch key {
            case kindKey: true
            case storageKey: value != .null && value != stored
            case woodcaseKey: changesOffset(value, below: ["strokeDashOffset"])
            case metadataKey: changesOffset(value, below: [namespace, "strokeDashOffset"])
            default: false
            }
            guard written else { continue }
            throw EditRefusal(
                code: .unknownProperty, address: address, property: path,
                message: "\(address) cannot take \(path): Pen has no dash offset, so a stroke "
                    + "always starts at the beginning of its dash. A file that still holds one keeps it, ignored; "
                    + "remove it with \(retiredDashOffsetStoragePath)=null."
            )
        }
    }

    /// The value the write gives `key`, when it writes one that differs from what the node
    /// holds; `nil` when it leaves the key as it was or removes it.
    private static func changed(
        _ key: PenMetadata.WoodcaseKey, in written: PenMetadata?, from current: PenMetadata?
    ) -> AnyCodable? {
        guard let written, let value = written[woodcase: key], value != .null, value != current?[woodcase: key]
        else { return nil }
        return value
    }
}

extension EditPlanner {
    /// The retired dash offset a node stores in its own `metadata.woodcase`, for
    /// ``refuseRetiredDashOffset(in:stored:address:)``.
    ///
    /// - Parameter node: The node, if it is stored.
    /// - Returns: The `strokeDashOffset` it holds, or `nil` when none.
    static func retiredDashOffset(on node: PenNode?) -> AnyCodable? {
        guard case let .dictionary(woodcase)? = node?.common.metadata?.extensions[PenMetadata.woodcaseNamespace]
        else { return nil }
        return woodcase["strokeDashOffset"]
    }

    /// The retired dash offset an override entry stores in its `metadata`, for
    /// ``refuseRetiredDashOffset(in:stored:address:)``.
    ///
    /// - Parameter entry: A `descendants` entry's properties, by raw key.
    /// - Returns: The `strokeDashOffset` under its `metadata.woodcase`, or `nil` when none.
    static func retiredDashOffset(inOverride entry: [String: AnyCodable]) -> AnyCodable? {
        guard case let .dictionary(metadata)? = entry["metadata"],
              case let .dictionary(woodcase)? = metadata[PenMetadata.woodcaseNamespace]
        else { return nil }
        return woodcase["strokeDashOffset"]
    }
}
