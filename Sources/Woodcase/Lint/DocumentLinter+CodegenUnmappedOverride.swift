//
//  DocumentLinter+CodegenUnmappedOverride.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/codegenUnmappedOverride`` check: an instance whose overrides no
/// declared prop reads.
///
/// `ReactEmitter` writes `<Card title="…" />` for an instance whose every `descendants`
/// key matches a prop's target node — that is what ``PropMapper`` is for. One key it
/// cannot match changes the whole strategy: the emitter *inlines* the component, cloning
/// the definition, patching the overrides onto the clone and emitting the expanded tree
/// in place of the tag, with a `codeGen` diagnostic (an error under `--strict`). The
/// pixels are right; the code is not. The component's reuse is gone at that call site,
/// and a design with a dozen such instances generates a dozen copies of one component.
///
/// **A definition that declares no `codegen.props` is never a finding.** Nothing was declared,
/// so nothing failed to map, and a component nobody has parameterized yet is a normal
/// stage of a design rather than a fault — reporting it would fire the check at every
/// instance of every plain component in the file.
///
/// **A key naming no descendant at all is not this finding either.** That is
/// ``LintCheck/overrideTargetNotFound``, which says the more specific thing and proposes
/// the more useful fix; reporting both would be one fault twice.
///
/// What is left divides in two, and the message says which one it is holding:
///
/// - a **named** descendant the definition never declared, which one `codegen.props` entry
///   fixes — so the message hands that entry over, prop name and path and all;
/// - an **unnamed** one, which no `codegen.props` entry can reach at all, because a path is a
///   run of child *names* (see ``ComponentAnalyzer/resolveDescendantPath(_:from:)``).
///   That instance inlines until the descendant is given a name, so the message asks for
///   the name first and the declaration second. It is the common case in a file drawn in
///   an editor rather than written by hand, where a wrapper frame is left unnamed.
///
/// Both remedies use the deep metadata key — `codegen.props.<name>=<path>` —
/// which merges one key rather than overwriting the object and dropping `codegen.role` or
/// `codegen.scroll` with it.
///
/// The check reads the ref's own `descendants` map, like the three override checks and
/// `unresolved-variable`, rather than expanding the instance.
extension DocumentLinter {
    /// The `codegen-unmapped-override` finding for one row, if it has one.
    ///
    /// - Parameters:
    ///   - row: The row to check. Only a `ref` has overrides to be unmapped.
    ///   - node: The row's node, resolved the way every other check reads it.
    ///   - context: The walk's shared state, for the definition the ref names.
    /// - Returns: One finding naming every unmapped key, or none.
    static func codegenUnmappedOverrideFindings(
        _ row: TreeRow,
        node: PenNode,
        in context: Context
    ) -> [LintFinding] {
        guard case let .ref(refData) = node.kind,
              let descendants = refData.descendants, !descendants.isEmpty,
              let definition = context.components[refData.ref],
              let metadata = definition.common.metadata,
              case let .dictionary(props) = metadata[woodcase: .props], !props.isEmpty
        else { return [] }

        var declared: Set<String> = []
        var forwards: [String: [Forward]] = [:]
        for case let .string(path) in props.values {
            // A path through an instance carries fields of the override it forwards, keyed by the
            // override's ID path, where the nested component has a prop for it.
            guard case let .forwards(target) = ComponentAnalyzer.forwarding(of: path, from: definition, entering: context.nested) else {
                if let id = ComponentAnalyzer.resolveDescendantPath(path, from: definition)?.id {
                    declared.insert(id)
                }
                continue
            }
            let field = ComponentAnalyzer.resolvePath(path, from: definition, entering: context.nested).field
            let type = ComponentAnalyzer.inferPropType(from: target.leaf, field: field).type
            forwards[target.key.joined(separator: String(NodeAddress.separator)), default: []]
                .append(Forward(type: type, leaf: target.drawn))
        }
        let inside = descendantsByID(of: definition)
        let unmapped = descendants.keys.sorted().compactMap { key -> (key: String, node: Descendant)? in
            guard !declared.contains(key), let found = inside[key] else { return nil }
            return (key, found)
        }
        let nested = nestedFindings(descendants, forwards: forwards, definition: definition, row, context)
        guard !unmapped.isEmpty else { return nested }

        return [finding(.codegenUnmappedOverride, row, message(for: unmapped, of: definition))] + nested
    }

    /// A prop that forwards into a nested instance, which an override keyed by its ID path is
    /// judged against.
    private struct Forward {
        /// The prop's type, which says the fields it carries.
        var type: PropType
        /// The nested node as drawn.
        var leaf: PenNode
    }

    /// The finding for the ID-path keys (`<refID>/<innerID>`) that change a node inside a nested
    /// instance in a way no prop carries: the judgment ``InstanceOverrides`` makes, field by
    /// field, so a key that changes nothing there, or only fields a forwarding prop carries,
    /// is no finding. A carried field is judged by its name, not by whether the prop can take
    /// the value written (a gradient where the prop takes one color), which only codegen reads.
    private static func nestedFindings(
        _ descendants: [String: PenDescendantOverride],
        forwards: [String: [Forward]],
        definition: PenNode,
        _ row: TreeRow,
        _ context: Context
    ) -> [LintFinding] {
        let changing: [(key: String, fields: [String])] = descendants.keys.sorted().compactMap { key in
            guard key.contains(NodeAddress.separator), let override = descendants[key] else { return nil }
            let path = key.split(separator: NodeAddress.separator).map(String.init)
            // A whole-node replacement of a node the path reaches is one only a copy draws,
            // whether or not a prop forwards to that node.
            if override.isObjectReplacement {
                let patch = PenDescendantOverride(properties: [:])
                let reached = InstanceOverrides.changedProperties(of: patch, at: path, in: definition, entering: context.nested)
                return reached == nil ? nil : (key, [])
            }
            let changed = InstanceOverrides.changedProperties(of: override, at: path, in: definition, entering: context.nested)
            let uncarried = (changed ?? []).filter { field in
                !(forwards[key] ?? []).contains { InstanceOverrides.forwardCarries(field, type: $0.type, leaf: $0.leaf) }
            }
            return uncarried.isEmpty ? nil : (key, uncarried)
        }
        guard !changing.isEmpty else { return [] }
        return [finding(.codegenUnmappedOverride, row, nestedMessage(for: changing, forwarded: Set(forwards.keys), in: definition, context))]
    }

    /// What the nested finding says: the keys, with the fields no prop carries where a prop
    /// forwards to the key, and how a prop comes to carry them.
    private static func nestedMessage(
        for changing: [(key: String, fields: [String])], forwarded: Set<String>, in definition: PenNode, _ context: Context
    ) -> String {
        let placed = InstanceOverrides.placedNodes(in: definition)
        let component = definition.common.name ?? NodeAddress.marker(forID: definition.id)
        let inners: [String] = changing.compactMap { entry in
            guard let first = entry.key.split(separator: NodeAddress.separator).first,
                  case let .ref(data)? = placed[String(first)]?.node.kind
            else { return nil }
            return context.components[data.ref]?.common.name ?? NodeAddress.marker(forID: data.ref)
        }
        let named = PenPropertyShape.list(changing.map { entry in
            forwarded.contains(entry.key) && !entry.fields.isEmpty
                ? "`\(entry.key)` (\(entry.fields.joined(separator: ", ")))" : "`\(entry.key)`"
        })
        let into = PenPropertyShape.list(Array(Set(inners)).sorted())
        return "overrides \(named) inside a nested instance of \(into) in \(component), which no prop of \(component) "
            + "carries, so `generate swiftui` inlines a whole copy of \(component) here instead of emitting a call. A prop "
            + "carries one field of one node: declare the prop on \(into), then forward it (a codegen.props path of "
            + "\(component) may walk through the instance, `<instance name>/<node name>`)."
    }

    // MARK: - The sentence

    /// What the finding says: which keys forced the inline, and the edit that would
    /// stop it for each.
    private static func message(
        for unmapped: [(key: String, node: Descendant)],
        of definition: PenNode
    ) -> String {
        let component = definition.common.name ?? NodeAddress.marker(forID: definition.id)
        let named = unmapped.map { entry in
            entry.node.path.map { "`\(entry.key)` (\($0))" } ?? "`\(entry.key)`"
        }
        let reads: String = unmapped.count == 1 ? "reads that descendant" : "read those descendants"
        var sentence = "overrides \(PenPropertyShape.list(named)) on \(component), which declares props in "
            + "codegen.props but none that \(reads), so `generate react` inlines a whole copy of "
            + "\(component) here instead of emitting a `<\(component) />` tag."

        let declarable: [String] = unmapped.compactMap { entry in
            guard let path = entry.node.path else { return nil }
            let prop: String = propName(for: entry.node.name ?? entry.key)
            return "codegen.props.\(prop)=\(path)"
        }
        if !declarable.isEmpty {
            sentence += " Declare \(declarable.count == 1 ? "it" : "them"): run `woodcase set <file> "
                + "\(definition.id) \(declarable.joined(separator: " "))`."
        }

        let anonymous = unmapped.filter { $0.node.path == nil }
        if !anonymous.isEmpty {
            let one: Bool = anonymous.count == 1
            let keys: [String] = anonymous.map { "`\($0.key)`" }
            let commands: [String] = anonymous.map { "`woodcase set <file> \($0.key) common.name=<name>`" }
            let subject: String = PenPropertyShape.list(keys)
            let runs: String = PenPropertyShape.list(commands)
            sentence += " \(subject) \(one ? "has" : "have") no name, and a codegen.props path is a run of child "
                + "names, so no entry can reach \(one ? "it" : "them") until \(one ? "it is" : "they are") "
                + "named: run \(runs), then declare the prop the same way."
        }
        return sentence
    }

    // MARK: - Reading the definition

    /// One descendant of a definition: the name it carries, and the `codegen.props` path that
    /// reaches it — `nil` when it, or an ancestor inside the component, has no name.
    struct Descendant: Friendly {
        /// The node's own name, or `nil` when it has none.
        let name: String?

        /// The `/`-separated path a `codegen.props` entry would spell, or `nil` when no path
        /// can name it.
        let path: String?
    }

    /// Every descendant of a definition by id, with the `codegen.props` path it answers to.
    ///
    /// Walked with ``ComponentAnalyzer/childNodes(of:)`` so the paths here are the ones
    /// ``ComponentAnalyzer/resolveDescendantPath(_:from:)`` resolves: a remedy this
    /// check prints is a path the emitter reads back. A node with no name — or under
    /// one with no name — is present with a `nil` path rather than absent, because it is
    /// still a real descendant an instance can override and the emitter still inlines
    /// for it; it is the *remedy* that differs, not whether there is a finding.
    private static func descendantsByID(of definition: PenNode) -> [String: Descendant] {
        var found: [String: Descendant] = [:]
        func walk(_ node: PenNode, prefix: String?) {
            for child in ComponentAnalyzer.childNodes(of: node) {
                let name = child.common.name
                let path: String? = if let prefix, let name {
                    prefix.isEmpty ? name : "\(prefix)/\(name)"
                } else {
                    nil
                }
                found[child.id] = Descendant(name: name, path: path)
                walk(child, prefix: path)
            }
        }
        walk(definition, prefix: "")
        return found
    }

    /// A prop name proposed from a descendant's name: `"Icon Label"` → `"iconLabel"`.
    ///
    /// A suggestion, not a rule — the author renames it freely. It is camelCase because
    /// the emitted prop becomes a TSX attribute, and a name with a space in it is not
    /// one a caller could type.
    private static func propName(for nodeName: String) -> String {
        let words = nodeName.split { !$0.isLetter && !$0.isNumber }
        guard let first = words.first else { return "prop" }
        let rest = words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return first.prefix(1).lowercased() + first.dropFirst() + rest.joined()
    }
}
