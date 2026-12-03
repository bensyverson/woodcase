//
//  PenStrokeDash+Spelling.swift
//  Woodcase
//

import Foundation

/// The two spellings of a dash in JSON that Woodcase holds untyped: an override, and the
/// nodes a `ref` writes into one or into its slot.
///
/// A file writes format 2.26's own `strokeDash`; Woodcase holds `metadata.woodcase.strokeDash`
/// everywhere, so that one rule reads, merges, undoes and replicates it. `stored` turns the
/// first into the second as it is read, `native` the second into the first as a file is
/// written (``PenDocument/spellingStrokeDashes()``, which does the same for typed nodes).
/// The file has no `null` dash, so none is held either (``canonicalizingNull(_:clears:)``).
extension PenStrokeDash {
    /// The format's own key.
    static let nativeKey = "strokeDash"

    /// Whether the native key can hold a value: a list of finite numbers.
    static func hasNativeSpelling(_ value: AnyCodable) -> Bool {
        guard case let .array(elements) = value else { return false }
        return elements.allSatisfy { element in
            switch element {
            case .int: true
            case let .double(number): number.isFinite
            default: false
            }
        }
    }

    /// Whether a node of a type draws a dash, and so holds one in metadata.
    static func dashes(_ type: PenNode.NodeType) -> Bool {
        PenMetadata.WoodcaseKey.strokeDash.naturalPathTypes.contains(type)
    }

    /// Keeps the dash of a metadata object that a native one beside it hides, when they
    /// differ (``PenMetadata/WoodcaseKey/shadowedStrokeDash``).
    ///
    /// - Parameters:
    ///   - keys: The `woodcase` keys being written.
    ///   - own: The metadata object written beside the native key.
    ///   - value: The native value, which is the one drawn.
    static func keepShadowed(in keys: inout [String: AnyCodable], own: [String: AnyCodable], under value: AnyCodable) {
        guard case let .dictionary(held)? = own[PenMetadata.woodcaseNamespace],
              let hidden = held[PenMetadata.WoodcaseKey.strokeDash.rawValue],
              hidden != value, hidden != .null
        else { return }
        keys[PenMetadata.WoodcaseKey.shadowedStrokeDash.rawValue] = hidden
    }

    // MARK: - Reading

    /// A node object as Woodcase holds it, with every dash it and its subtree write
    /// natively moved into metadata. Nothing else in it is touched.
    static func stored(inNode object: [String: AnyCodable]) -> [String: AnyCodable] {
        var result = stored(inChildrenOf: object)
        guard case let .string(typeName)? = object[PenDescendantOverride.typeKey],
              let type = PenNode.NodeType(rawValue: typeName)
        else { return result }
        if type == .ref {
            result = mappingDescendants(of: result) { entry in
                guard entry[PenDescendantOverride.typeKey] == nil else { return stored(inNode: entry) }
                return canonicalizingNull(movingToStored(stored(inChildrenOf: entry)), clears: true)
            }
        }
        guard type == .ref || dashes(type) else { return result }
        return canonicalizingNull(movingToStored(result), clears: type == .ref)
    }

    /// An object with a `null` metadata dash in the form reading its file back gives: the
    /// empty, solid list where it `clears` a component's dash (a `ref` and an override),
    /// and otherwise no key. Unchanged when it holds no `null` dash.
    static func canonicalizingNull(_ object: [String: AnyCodable], clears: Bool) -> [String: AnyCodable] {
        var metadata = woodcaseObject(object[metadataKey])
        let key = PenMetadata.WoodcaseKey.strokeDash.rawValue
        guard metadata.keys[key] == .null else { return object }
        metadata.keys[key] = clears ? .array([]) : Optional.none
        var result = object
        result[metadataKey] = metadata.value
        return result
    }

    /// Properties with the nodes their `children` write read (``stored(inNode:)``).
    static func stored(inChildrenOf object: [String: AnyCodable]) -> [String: AnyCodable] {
        mappingChildren(of: object, stored(inNode:))
    }

    // MARK: - Writing

    /// An override as a file writes it: a patch's metadata dash in the native key, or the
    /// replacement node it writes spelled (``native(inNode:)``).
    static func native(inOverride properties: [String: AnyCodable]) -> [String: AnyCodable] {
        guard properties[PenDescendantOverride.typeKey] == nil else { return native(inNode: properties) }
        return movingToNative(native(inChildrenOf: properties), emptyForNull: true)
    }

    /// Properties with the nodes their `children` write spelled (``native(inNode:)``).
    static func native(inChildrenOf object: [String: AnyCodable]) -> [String: AnyCodable] {
        mappingChildren(of: object, native(inNode:))
    }

    /// A node object as a file writes it, its subtree with it.
    private static func native(inNode object: [String: AnyCodable]) -> [String: AnyCodable] {
        var result = native(inChildrenOf: object)
        guard case let .string(typeName)? = object[PenDescendantOverride.typeKey],
              let type = PenNode.NodeType(rawValue: typeName)
        else { return result }
        if type == .ref {
            result = mappingDescendants(of: result, native(inOverride:))
        }
        guard type == .ref || dashes(type) else { return result }
        return movingToNative(result, emptyForNull: type == .ref)
    }

    // MARK: - Private

    static let metadataKey = "metadata"

    /// An object with its native dash in metadata; unchanged when it writes none. A
    /// `null` removes the metadata dash.
    private static func movingToStored(_ object: [String: AnyCodable]) -> [String: AnyCodable] {
        var result = object
        guard let value = result.removeValue(forKey: nativeKey) else { return object }
        var metadata = woodcaseObject(result[metadataKey])
        keepShadowed(in: &metadata.keys, own: metadata.object, under: value)
        metadata.keys[PenMetadata.WoodcaseKey.strokeDash.rawValue] = value == .null ? Optional.none : value
        result[metadataKey] = metadata.value
        return result
    }

    /// A ref object with each of its `descendants` entries replaced.
    static func mappingDescendants(
        of object: [String: AnyCodable], _ transform: ([String: AnyCodable]) -> [String: AnyCodable]
    ) -> [String: AnyCodable] {
        guard case let .dictionary(descendants)? = object["descendants"] else { return object }
        var result = object
        result["descendants"] = .dictionary(descendants.mapValues { entry in
            guard case let .dictionary(properties) = entry else { return entry }
            return .dictionary(transform(properties))
        })
        return result
    }

    /// An object with its metadata dash in the native key; unchanged when it holds none the
    /// key can say. A `null`, which clears a component's dash, is written as the empty list
    /// where `emptyForNull`, and otherwise dropped.
    static func movingToNative(
        _ object: [String: AnyCodable], emptyForNull: Bool
    ) -> [String: AnyCodable] {
        var metadata = woodcaseObject(object[metadataKey])
        let key = PenMetadata.WoodcaseKey.strokeDash.rawValue
        guard let value = metadata.keys[key], value == .null || hasNativeSpelling(value) else { return object }
        metadata.keys[key] = nil
        var result = object
        if value != .null {
            result[nativeKey] = value
        } else if emptyForNull {
            result[nativeKey] = .array([])
        }
        result[metadataKey] = metadata.value
        return result
    }

    /// A metadata value taken apart: the object and its `woodcase` keys.
    static func woodcaseObject(_ value: AnyCodable?) -> WoodcaseObject {
        let object: [String: AnyCodable] = if case let .dictionary(object)? = value {
            object
        } else {
            [:]
        }
        let keys: [String: AnyCodable] = if case let .dictionary(keys)? = object[PenMetadata.woodcaseNamespace] {
            keys
        } else {
            [:]
        }
        return WoodcaseObject(object: object, keys: keys)
    }

    /// A metadata object and its `woodcase` keys, put back together by ``value``.
    struct WoodcaseObject {
        let object: [String: AnyCodable]
        var keys: [String: AnyCodable]

        /// The metadata value, or `nil` when nothing but its `woodcase` type is left.
        var value: AnyCodable? {
            var result = object
            result[PenMetadata.woodcaseNamespace] = keys.isEmpty ? nil : .dictionary(keys)
            let type = result["type"]
            if result.keys.allSatisfy({ $0 == "type" }), type == nil || type == .string(PenMetadata.woodcaseType) {
                return nil
            }
            if type == nil {
                result["type"] = .string(PenMetadata.woodcaseType)
            }
            return .dictionary(result)
        }
    }

    /// Properties with each node of their `children` list replaced.
    static func mappingChildren(
        of object: [String: AnyCodable], _ transform: ([String: AnyCodable]) -> [String: AnyCodable]
    ) -> [String: AnyCodable] {
        guard case let .array(children)? = object[PenNodePatcher.childrenKey] else { return object }
        var result = object
        result[PenNodePatcher.childrenKey] = .array(children.map { child in
            guard case let .dictionary(node) = child else { return child }
            return .dictionary(transform(node))
        })
        return result
    }
}
