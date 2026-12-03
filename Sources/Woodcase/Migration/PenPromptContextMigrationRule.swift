//
//  PenPromptContextMigrationRule.swift
//  Woodcase
//

import Foundation

/// Turns the `prompt` and `context` nodes of a pre-2.22 document into notes, the way
/// Pen 0.3.22 does when it opens one.
///
/// Format 2.22 removed both types. Each becomes a `note` whose `color` is ``promptTint``
/// or ``contextTint``, replacing any `metadata.woodcase.tint` it held. A prompt's `model`
/// is dropped, as Pen drops it, and so are
/// `woodcase.state` and `woodcase.requestedBy`, which described a run queue that no longer
/// exists. Everything else about the node is kept: its id, place, size, content, text
/// style, entity keys and other metadata.
///
/// A `ref`'s property patch for one of these nodes loses the same keys, and metadata it
/// replaces loses its tint; a replacement object or slot child of either type converts
/// like any other node. A patch names its node only by id, so one whose id a node of a
/// kept type also carries is left as written.
///
/// A file declaring 2.22 or later is left alone: it should hold neither type, and a node
/// that does is kept as an unknown one rather than rewritten.
public struct PenPromptContextMigrationRule: PenMigrationRule {
    /// The paper color Pen gives what was a prompt.
    public static let promptTint = "#AEDEFF"

    /// The paper color Pen gives what was a context.
    public static let contextTint = "#DBDEE1"

    /// Creates the rule.
    public init() {}

    /// Format 2.22, which removed the two types.
    public let target = PenFormatVersion(major: 2, minor: 22)

    /// The two removed types.
    private enum RemovedType: String, CaseIterable {
        case prompt
        case context

        var tint: String {
            switch self {
            case .prompt: PenPromptContextMigrationRule.promptTint
            case .context: PenPromptContextMigrationRule.contextTint
            }
        }
    }

    /// The node keys this rule reads or writes, as the file spells them.
    private enum Key {
        static let type = "type"
        static let id = "id"
        static let children = "children"
        static let descendants = "descendants"
        static let metadata = "metadata"
        static let model = "model"
        static let color = "color"
        /// The color Woodcase used to keep in metadata.
        static let tint = "tint"
        /// The run queue's requester; the convention no longer has the key.
        static let requestedBy = "requestedBy"
        static let noteType = "note"
    }

    /// Whether a document's bytes could hold a `prompt` or `context` node: a `type` key
    /// with one of those values.
    ///
    /// - Parameter data: The raw bytes of a .pen file.
    /// - Returns: `false` when no `type` key has either value.
    public func mayApply(to data: Data) -> Bool {
        RemovedType.allCases.contains { Self.hasType($0.rawValue, in: data) }
    }

    /// Whether migrating a file's bytes would rewrite a node of either type.
    ///
    /// - Parameters:
    ///   - data: The raw bytes of a .pen file.
    ///   - version: The version it declares, or `nil` for none.
    /// - Returns: `true` only for a version older than ``target`` whose tree holds one.
    func rewrites(_ data: Data, declaring version: String?) -> Bool {
        if let version = version.flatMap(PenFormatVersion.init), version >= target {
            return false
        }
        guard mayApply(to: data),
              let tree = try? JSONDecoder().decode([String: AnyCodable].self, from: data)
        else { return false }
        return PenLegacyMigrator.migrate(tree, rules: [self]) != tree
    }

    /// Rewrites the property patches that override a node of either type, which name no
    /// type of their own.
    public func apply(toDocument document: inout [String: AnyCodable], diagnostics: PenDiagnosticCollector?) {
        var removed: [String: RemovedType] = [:]
        var kept: Set<String> = []
        Self.collect(.dictionary(document), into: &removed, kept: &kept)
        // Which node such an id means is unknown, and rewriting the wrong one loses data.
        removed = removed.filter { !kept.contains($0.key) }
        guard !removed.isEmpty, let children = document[Key.children] else { return }
        document[Key.children] = patched(children, removed: removed, diagnostics: diagnostics)
    }

    /// Converts one node of either type into a note.
    public func apply(toNode node: inout [String: AnyCodable], id: String?, diagnostics: PenDiagnosticCollector?) {
        guard let type = Self.removedType(of: node) else { return }
        node[Key.type] = .string(Key.noteType)
        let lost = strip(&node, replacingWith: type.tint)
        node[Key.color] = .string(type.tint)
        let converted = "A \(type.rawValue) node became a note (format \(target) removed the type)"
        if lost.isEmpty {
            diagnostics?.notice(converted + ".", stage: .migration, nodeID: id)
        } else {
            diagnostics?.warn(converted + "; dropped \(lost.joined(separator: ", ")).", stage: .migration, nodeID: id)
        }
    }

    // MARK: - Private

    /// Drops what a note does not keep, the metadata tint among it: the note's color
    /// says what `color` does.
    ///
    /// - Returns: What was dropped or replaced, each described with its value.
    private func strip(_ node: inout [String: AnyCodable], replacingWith color: String) -> [String] {
        var lost: [String] = []
        if let model = node.removeValue(forKey: Key.model) {
            lost.append("model \(Self.spell(model))")
        }
        var metadata = PenMetadata(type: nil)
        switch node[Key.metadata] {
        case let .dictionary(object)?: metadata = PenMetadata(object: object)
        case nil, .null?: break
        default: return lost
        }
        // Read before anything is written: a bare `requestedBy` is Woodcase's only where
        // the other bare note keys are.
        let readsBareKeys = metadata.type == PenMetadata.oldPostItType || metadata[woodcase: .type] != nil
        if let state = metadata[woodcase: .state] {
            lost.append("state \(Self.spell(state))")
            metadata[woodcase: .state] = nil
        }
        if case var .dictionary(keys)? = metadata.extensions[PenMetadata.woodcaseNamespace],
           let requester = keys.removeValue(forKey: Key.requestedBy)
        {
            lost.append("requestedBy \(Self.spell(requester))")
            metadata.extensions[PenMetadata.woodcaseNamespace] = keys.isEmpty ? nil : .dictionary(keys)
        }
        if readsBareKeys, let requester = metadata.extensions.removeValue(forKey: Key.requestedBy) {
            lost.append("requestedBy \(Self.spell(requester))")
        }
        if case var .dictionary(keys)? = metadata.extensions[PenMetadata.woodcaseNamespace],
           let previous = keys.removeValue(forKey: Key.tint)
        {
            if previous != .string(color) {
                lost.append("tint \(Self.spell(previous)) (now \(color))")
            }
            metadata.extensions[PenMetadata.woodcaseNamespace] = keys.isEmpty ? nil : .dictionary(keys)
        }
        if readsBareKeys, let previous = metadata.extensions.removeValue(forKey: Key.tint), previous != .string(color) {
            lost.append("tint \(Self.spell(previous)) (now \(color))")
        }
        if node[Key.metadata] != nil {
            node[Key.metadata] = .dictionary(metadata.object)
        }
        return lost
    }

    /// A subtree with every property patch of a removed node rewritten.
    private func patched(
        _ value: AnyCodable, removed: [String: RemovedType], diagnostics: PenDiagnosticCollector?
    ) -> AnyCodable {
        switch value {
        case let .array(items):
            return .array(items.map { patched($0, removed: removed, diagnostics: diagnostics) })
        case var .dictionary(object):
            if let children = object[Key.children] {
                object[Key.children] = patched(children, removed: removed, diagnostics: diagnostics)
            }
            if case let .dictionary(descendants)? = object[Key.descendants] {
                var result: [String: AnyCodable] = [:]
                for (path, override) in descendants {
                    var override = patched(override, removed: removed, diagnostics: diagnostics)
                    if case var .dictionary(patch) = override, patch[Key.type] == nil,
                       let target = path.split(separator: "/").last, let type = removed[String(target)]
                    {
                        rewrite(&patch, of: type, path: path, diagnostics: diagnostics)
                        override = .dictionary(patch)
                    }
                    result[path] = override
                }
                object[Key.descendants] = .dictionary(result)
            }
            return .dictionary(object)
        default:
            return value
        }
    }

    /// Rewrites one property patch: only the keys it sets are touched.
    private func rewrite(
        _ patch: inout [String: AnyCodable], of type: RemovedType, path: String,
        diagnostics: PenDiagnosticCollector?
    ) {
        var lost: [String] = []
        if patch[Key.metadata] != nil {
            lost = strip(&patch, replacingWith: type.tint)
        } else if let model = patch.removeValue(forKey: Key.model) {
            lost = ["model \(Self.spell(model))"]
        }
        guard !lost.isEmpty else { return }
        diagnostics?.warn(
            "An override of a \(type.rawValue) node, now a note, dropped \(lost.joined(separator: ", ")).",
            stage: .migration,
            nodeID: path
        )
    }

    /// The ids of every node of either type, and of every other node, wherever it sits.
    private static func collect(
        _ value: AnyCodable, into removed: inout [String: RemovedType], kept: inout Set<String>
    ) {
        switch value {
        case let .array(items):
            for item in items {
                collect(item, into: &removed, kept: &kept)
            }
        case let .dictionary(object):
            // An object with no type is the root or a property patch, not a node.
            if object[Key.type] != nil, case let .string(id)? = object[Key.id] {
                if let type = removedType(of: object) {
                    removed[id] = type
                } else {
                    kept.insert(id)
                }
            }
            if let children = object[Key.children] {
                collect(children, into: &removed, kept: &kept)
            }
            if case let .dictionary(descendants)? = object[Key.descendants] {
                for override in descendants.values {
                    collect(override, into: &removed, kept: &kept)
                }
            }
        default:
            break
        }
    }

    private static func removedType(of node: [String: AnyCodable]) -> RemovedType? {
        guard case let .string(type)? = node[Key.type] else { return nil }
        return RemovedType(rawValue: type)
    }

    /// A dropped value as a message shows it.
    private static func spell(_ value: AnyCodable) -> String {
        if case let .string(text) = value {
            return "\"\(text)\""
        }
        return PenPostIt.json(value)
    }

    /// Whether the bytes hold `"type"`, a colon and `"value"`, whitespace aside.
    private static func hasType(_ value: String, in data: Data) -> Bool {
        let needle = Data("\"\(value)\"".utf8)
        let key = Data("\"\(Key.type)\"".utf8)
        var start = data.startIndex
        while let found = data.range(of: needle, in: start ..< data.endIndex) {
            var index = skipSpace(before: found.lowerBound, in: data)
            if index > data.startIndex, data[index - 1] == UInt8(ascii: ":") {
                index = skipSpace(before: index - 1, in: data)
                if data[data.startIndex ..< index].suffix(key.count).elementsEqual(key) {
                    return true
                }
            }
            start = found.upperBound
        }
        return false
    }

    /// The index after the last byte before `end` that is not JSON whitespace.
    private static func skipSpace(before end: Data.Index, in data: Data) -> Data.Index {
        var index = end
        while index > data.startIndex, [0x20, 0x09, 0x0A, 0x0D].contains(data[index - 1]) {
            index -= 1
        }
        return index
    }
}
