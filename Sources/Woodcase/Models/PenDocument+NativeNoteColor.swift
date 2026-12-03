//
//  PenDocument+NativeNoteColor.swift
//  Woodcase
//

import Foundation

/// Moves the paper color Woodcase used to keep in a note's metadata into the format's
/// own `color`.
///
/// This runs on a file of any version Woodcase writes, 2.26 included: Pen keeps the
/// metadata when it migrates a Woodcase file and gives the note no color.
extension PenDocument {
    /// The metadata key the color was kept under.
    private static let retiredTintKey = "tint"

    /// This document with every `metadata.woodcase.tint` on a note, on a `ref`'s
    /// override of one, or on a note a `ref` writes into an override or a slot, moved
    /// into `color`.
    ///
    /// A note that already has a color keeps it, and its metadata. A tint that is no hex
    /// color stays where it is.
    ///
    /// - Parameter diagnostics: Told of a tint that could not move.
    /// - Returns: The rewritten document.
    func adoptingNativeNoteColor(diagnostics: PenDiagnosticCollector?) -> PenDocument {
        var notes: Set<String> = []
        var holdsRef = false
        var holdsTint = false
        var writesNodes = false
        var pending = allPageChildren
        while let node = pending.popLast() {
            switch node.kind {
            case .note:
                notes.insert(node.id)
                holdsTint = holdsTint || node.common.metadata.flatMap(Self.tint) != nil
            case let .ref(data):
                holdsRef = true
                writesNodes = writesNodes || data.rootOverrides?["children"] != nil
                    || data.descendants?.values.contains(where: \.writesChildren) == true
            default:
                break
            }
            pending += node.kind.inlineChildren
        }
        guard holdsTint || writesNodes || (holdsRef && !notes.isEmpty) else { return self }
        return mappingPageChildren { children in
            PenTreeRewrite.rewrite(children, context: ()) { node, _ in
                .descend(Self.moved(node, notes: notes, diagnostics: diagnostics), ())
            }
        }
    }

    private static func moved(
        _ node: PenNode, notes: Set<String>, diagnostics: PenDiagnosticCollector?
    ) -> PenNode {
        var node = node
        switch node.kind {
        case var .note(data):
            guard data.color == nil, let metadata = node.common.metadata, let written = tint(metadata) else { return node }
            guard let color = color(written) else {
                diagnostics?.warn(
                    "The note's metadata tint is no hex color; it stays in the metadata, and the note draws in the default.",
                    stage: .migration, nodeID: node.id
                )
                return node
            }
            data.color = .literal(color)
            node.kind = .note(data)
            node.common.metadata = removingTint(from: metadata)
        case var .ref(data):
            var changed = false
            if let children = data.rootOverrides?["children"] {
                let moved = movedWritten(children)
                changed = moved != children
                data.rootOverrides?["children"] = moved
            }
            var descendants = data.descendants ?? [:]
            for (path, override) in descendants {
                if override.writesChildren {
                    var override = override
                    if override.isObjectReplacement {
                        guard case let .dictionary(object) = movedWritten(.dictionary(override.properties)) else { continue }
                        override.properties = object
                    } else {
                        override.properties["children"] = override.properties["children"].map(movedWritten)
                    }
                    changed = changed || override != descendants[path]
                    descendants[path] = override
                    continue
                }
                guard let target = path.split(separator: "/").last, notes.contains(String(target)),
                      override.properties["color"] == nil,
                      case let .dictionary(object)? = override.properties["metadata"],
                      let written = tint(PenMetadata(object: object)), let color = color(written)
                else { continue }
                var override = override
                override.properties["color"] = .string(color)
                override.properties["metadata"] = removingTint(from: PenMetadata(object: object))
                    .map { .dictionary($0.object) }
                descendants[path] = override
                changed = true
            }
            guard changed else { return node }
            data.descendants = data.descendants == nil ? nil : descendants
            node.kind = .ref(data)
        default:
            break
        }
        return node
    }

    /// Nodes a `ref` writes, as raw JSON, with each note's tint moved to its color.
    private static func movedWritten(_ value: AnyCodable) -> AnyCodable {
        switch value {
        case let .array(items):
            return .array(items.map(movedWritten))
        case var .dictionary(object):
            if object["type"] == .string(PenNode.NodeType.note.rawValue), object["color"] == nil,
               case let .dictionary(metadata)? = object["metadata"],
               let written = tint(PenMetadata(object: metadata)), let color = color(written)
            {
                object["color"] = .string(color)
                object["metadata"] = removingTint(from: PenMetadata(object: metadata)).map { .dictionary($0.object) }
            }
            object["children"] = object["children"].map(movedWritten)
            if case let .dictionary(descendants)? = object["descendants"] {
                object["descendants"] = .dictionary(descendants.mapValues(movedWritten))
            }
            return .dictionary(object)
        default:
            return value
        }
    }

    /// The tint as written: under the Woodcase namespace, or bare on an old-style
    /// post-it.
    private static func tint(_ metadata: PenMetadata) -> AnyCodable? {
        if case let .dictionary(keys)? = metadata.extensions[PenMetadata.woodcaseNamespace], let value = keys[retiredTintKey] {
            return value
        }
        return metadata.type == PenMetadata.oldPostItType ? metadata.extensions[retiredTintKey] : nil
    }

    private static func color(_ value: AnyCodable) -> String? {
        guard case let .string(text) = value, text.hasPrefix("#"), PenHexColor(text) != nil else { return nil }
        return text
    }

    /// The metadata without the tint, or `nil` when nothing but its type is left.
    private static func removingTint(from metadata: PenMetadata) -> PenMetadata? {
        var metadata = metadata
        if case var .dictionary(keys)? = metadata.extensions[PenMetadata.woodcaseNamespace] {
            keys[retiredTintKey] = nil
            metadata.extensions[PenMetadata.woodcaseNamespace] = keys.isEmpty ? nil : .dictionary(keys)
        }
        if metadata.type == PenMetadata.oldPostItType {
            metadata.extensions[retiredTintKey] = nil
        }
        let isEmpty = metadata.extensions.isEmpty
            && [nil, PenMetadata.woodcaseNamespace, PenMetadata.oldPostItType].contains(metadata.type)
        return isEmpty ? nil : metadata
    }
}
