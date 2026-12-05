//
//  ComponentCatalog.swift
//  Woodcase
//

import Foundation

/// A document's components, each variants set with its axes and variants: what
/// `woodcase components` prints.
///
/// Imported components are not listed: the listing is of what the file defines.
package struct ComponentCatalog: Friendly {
    /// One component, variants set or variant.
    package struct Entry: Friendly {
        /// Which of the three a row is.
        package enum Kind: String, Friendly {
            /// A reusable node.
            case component

            /// A variants set.
            case variants

            /// A variant of a set.
            case variant
        }

        /// The node id, which a `ref` names.
        package var id: String

        /// The node's name path.
        package var path: String

        /// What the node is.
        package var kind: Kind

        /// A set's axes, each with its values, the first the default.
        package var axes: [String: [String]]?

        /// The axis values a variant asks for; empty for one matching any.
        package var values: [String: String]?

        /// How many `ref`s name it, those inside definitions included. A set counts
        /// the ones naming its variants too.
        package var instances: Int

        /// A set's variants, in the order they are matched.
        package var variants: [Entry]?
    }

    /// The document's revision, to quote back on the write that follows.
    package var documentRevision: String

    /// The components, in document order.
    package var components: [Entry]

    /// Lists a document's components.
    ///
    /// - Parameter document: The document.
    package init(of document: EditableDocument) {
        var references: [String: Int] = [:]
        for node in document.nodes.values {
            if case let .ref(data) = node.kind {
                references[data.ref, default: 0] += 1
            }
        }
        var found: [Entry] = []
        var members: Set<String> = []
        var pending = Array(document.allRootIDs.reversed())
        while let id = pending.popLast() {
            pending += (document.children[id] ?? []).reversed()
            guard let node = document.nodes[id], node.isComponentDefinition, !members.contains(id) else { continue }
            var entry = Entry(
                id: id, path: document.namePath(of: id), kind: .component, instances: references[id] ?? 0
            )
            if node.isVariantSet, let subtree = try? document.materializeSubtree(rootID: id) {
                let variants = ComponentVariantSet(subtree).members.map { member in
                    members.insert(member.id)
                    return Entry(
                        id: member.id, path: document.namePath(of: member.id), kind: .variant,
                        values: member.values, instances: references[member.id] ?? 0
                    )
                }
                entry.kind = .variants
                entry.axes = node.declaredAxes
                entry.variants = variants
                entry.instances += variants.reduce(0) { $0 + $1.instances }
            }
            found.append(entry)
        }
        components = found
        documentRevision = document.documentRevision
    }

    /// One line a component, each set's variants indented under it.
    package var text: String {
        guard !components.isEmpty else { return "this document has no components" }
        return components.flatMap { entry in
            [Self.line(entry)] + (entry.variants ?? []).map { "  " + Self.line($0) }
        }.joined(separator: "\n")
    }

    private static func line(_ entry: Entry) -> String {
        var columns = [entry.path, entry.id, entry.kind.rawValue]
        if let axes = entry.axes, !axes.isEmpty {
            columns.append(axes.keys.sorted().map { "\($0)=\((axes[$0] ?? []).joined(separator: "|"))" }.joined(separator: " "))
        }
        if let values = entry.values {
            let listed = values.keys.sorted().map { "\($0)=\(values[$0] ?? "")" }.joined(separator: " ")
            columns.append(listed.isEmpty ? "any" : listed)
        }
        columns.append("\(entry.instances) \(entry.instances == 1 ? "instance" : "instances")")
        return columns.joined(separator: "  ")
    }
}
