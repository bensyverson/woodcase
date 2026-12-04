//
//  FillInstanceDetacher.swift
//  Woodcase
//

import Foundation

/// Detaches, in place, the instances of some components that a stored ref's overrides
/// write: in slot fills, and as `descendants` entries that replace a node outright.
///
/// A slot fill is inline .pen JSON — the `children` of an entry in a ref's `descendants`
/// map — and so is an entry that replaces a node with a whole `type: ref` node, or one
/// that repoints a nested `ref` by writing `ref` over it, so an instance written any of
/// those ways is no stored node and no ``EditOperation/DetachRef`` can
/// reach it. When a delete removes the component it names, it is detached where it
/// stands instead: its JSON is replaced by its expansion one level, exactly as a stored
/// detach writes it (``EditableDocument/detachPlans(deleting:)``). The nested instances of
/// the removed components expand in turn, one that would close a cycle is left out, and
/// the fills the expansion's own instances write are detached by the same rule — so no
/// `ref` survives that names a removed component.
///
/// Every other byte of a fill stays as written, as ``SlotJSON`` keeps it, and so does
/// every entry of a filled instance's own `descendants` that the expansion does not
/// apply (``PenOverrideKeyResolver/applies(_:among:)``). The ids a
/// detach takes are derived, as a stored detach's are
/// (``SubtreeIDPlan/detaching(_:refID:replica:avoiding:)``), namespaced by the instance's
/// expanded address, so the same document detaches to the same ids. A replacement keeps
/// the id its entry was written with: the expansion gives the replaced node the id of
/// the node it replaces, whatever the entry says. A repoint is first read as the
/// replacement that draws the same (``RepointReplacement``), then detached as one.
struct FillInstanceDetacher {
    /// The components whose instances are detached — the ones a delete removes.
    let components: Set<String>

    /// Component id → component, for the expansion.
    let registry: [String: PenNode]

    /// The expansion's override-key resolvers.
    let cache: PenRefExpander.ResolverCache

    /// The collaborative replica doing the detach, or `nil` outside a session.
    let replica: PeerID?

    /// Every id in use, the derived ones added as they are taken.
    var taken: Set<String>

    /// The ids written in fills and in place of nodes that stay, which a copy's must not
    /// repeat (``SubtreeIDPlan/detachingFills(in:refID:replica:avoiding:holding:)``).
    var held: Set<String> = []

    /// What each connector end naming a detached instance, or a node drawn inside it,
    /// names once it is detached: expanded address → the copy's address (`Card1/Btn2/Label`
    /// → `Card1/<derived>`), for the instances ``detaching(entry:key:base:found:)``
    /// detaches where its caller's addresses reach them.
    ///
    /// The instances an expansion's own fills write (``detachingFills(within:)``) answer
    /// to the expansion's ids, not to addresses a connector end can spell, so they add
    /// nothing here — as a stored detach's ``EditableDocument/PlannedDetach/endMapping``
    /// does not reach them either.
    var endMapping: [String: String] = [:]

    /// How the keys that reach each detached instance from outside move; one detached
    /// inside another's expansion is that one's ``DetachRekey/inner``.
    var rekeys: [DetachRekey] = []

    /// Each repoint detached where outside keys may name the repointed node.
    var repointed: [Repointed] = []

    /// One repoint detached.
    struct Repointed: Friendly {
        /// The steps a key naming the repointed node ends in
        /// (``RepointReplacement/position``).
        var position: [String]

        /// The id of the copy now written in the node's place.
        var replacementID: String
    }

    /// The JSON key naming the component an instance places.
    private static let refKey = "ref"

    /// One instance a walk meets.
    struct Site {
        /// The instance's JSON, its id the one it answers to.
        var node: [String: AnyCodable]

        /// The expanded-id prefix it answers to (`Card1/`).
        var base: String

        /// The id it answers to under ``base``.
        var id: String

        /// Whether it is a `descendants` entry replacing a node outright, rather than a
        /// node of a fill.
        var replaces: Bool

        /// For a replacement, the id its entry writes, which keys name it by.
        var writtenID: String?

        /// For one written as a repoint, read as the replacement that draws the same,
        /// where a key naming the repointed node ends (``RepointReplacement/position``).
        var position: [String]?

        /// Whether it is written as a repoint.
        var repoints: Bool {
            position != nil
        }

        /// Its expanded address.
        var address: String {
            base + id
        }
    }

    /// What becomes of one instance a walk meets.
    enum Outcome {
        /// It stays as written.
        case keep
        /// Its JSON is replaced.
        case replace(AnyCodable)
        /// It is left out: it would close a cycle, and what it drew goes with the delete.
        case drop
    }

    // MARK: - Entries

    /// A `descendants` entry with every instance of ``components`` it writes detached:
    /// the entry itself when it replaces a node with one, and every one at every depth
    /// of its fill and of the fills its other instances write.
    ///
    /// - Parameters:
    ///   - entry: The entry's raw properties.
    ///   - key: Its key in the ref's `descendants` map.
    ///   - base: The expanded-id prefix the ref's own nodes answer to (`Card1/`).
    ///   - found: The address of each instance detached, appended in tree order.
    /// - Returns: The rewritten entry, or `nil` for a replacement left out because it
    ///   would close a cycle — the node it replaced shows through again.
    ///
    /// `position` is given for the replacement a repoint was read as
    /// (``RepointReplacement/position``).
    mutating func detaching(
        entry: [String: AnyCodable], key: String, base: String, position: [String]? = nil, found: inout [String]
    ) -> [String: AnyCodable]? {
        detaching(entry: entry, key: key, base: base, position: position, chain: [], found: &found)
    }

    /// Reads the `descendants` entries that repoint a nested `ref` at one of some
    /// components.
    ///
    /// - Parameters:
    ///   - components: The components.
    ///   - registry: Component id → component, asked only when an entry names one.
    ///   - cache: The override-key resolvers.
    static func repoints(
        of components: Set<String>, registry: @escaping () -> [String: PenNode], cache: PenRefExpander.ResolverCache
    ) -> Repoints {
        { host, key in
            guard case let .dictionary(map)? = host[SlotJSON.descendantsKey], case let .dictionary(entry)? = map[key],
                  let target = RepointReplacement.target(of: entry), components.contains(target),
                  let node = SlotJSON.node(from: .dictionary(host))
            else { return nil }
            return RepointReplacement(key: key, of: node, registry: registry(), cache: cache)
        }
    }

    /// The instances of some components a `descendants` entry writes: the instances
    /// ``detaching(entry:key:base:found:)`` would replace.
    ///
    /// - Parameters:
    ///   - components: The components.
    ///   - entry: The entry's raw properties.
    ///   - key: Its key in the ref's `descendants` map.
    ///   - base: The expanded-id prefix the ref's own nodes answer to.
    ///   - applies: Which entries of a filled instance's own map to read; every one by
    ///     default.
    /// - Returns: Each instance's site, in tree order.
    static func instances(
        of components: Set<String>, inEntry entry: [String: AnyCodable], key: String, base: String,
        applies: KeyFilter = { _, _, _ in true },
        position: [String]? = nil,
        repoints: Repoints
    ) -> [Site] {
        var found: [Site] = []
        _ = visit(
            entry: entry, key: key, base: base, components: components, applies: applies, position: position,
            repoints: repoints
        ) { site in
            found.append(site)
            return .keep
        }
        return found
    }

    /// A tree whose `ref` nodes' fills are detached, as ``detaching(entry:key:base:found:)``.
    ///
    /// - Parameter node: The tree, children inline — an expansion about to be inserted.
    /// - Returns: The tree with its instances' fills rewritten.
    mutating func detachingFills(within node: PenNode) -> PenNode {
        // The expansion's ids are no address a connector end spells.
        let ends = endMapping
        defer { endMapping = ends }
        return detachingFills(within: node, chain: [])
    }

    // MARK: - Private

    /// ``detaching(entry:key:base:found:)``, carrying the components already expanded on
    /// this chain, so a fill that leads back to one of them ends the walk.
    private mutating func detaching(
        entry: [String: AnyCodable], key: String, base: String, position: [String]?, chain: Set<String>,
        found: inout [String]
    ) -> [String: AnyCodable]? {
        let applies = applying
        let repoints = Self.repoints(of: components, registry: { [registry] in registry }, cache: cache)
        return Self.visit(
            entry: entry, key: key, base: base, components: components, applies: applies, position: position,
            repoints: repoints
        ) { site in
            found.append(site.address)
            return detached(site, chain: chain)
        }
    }

    /// Answers whether the expansion applies a key of an instance's `descendants`, for
    /// the instance of one component. A component the registry does not hold has no key
    /// that can be judged, and every one counts as applied.
    private var applying: KeyFilter {
        { [registry, cache] ref, key, map in
            guard let (component, _) = PenRefExpander.resolveChain(
                of: ref, registry: registry, visited: [], loops: cache.loops
            ) else { return true }
            return cache.resolver(for: ref, component: component, registry: registry).applies(key, among: map)
        }
    }

    /// One instance's replacement: its expansion one level, fills detached, ids derived —
    /// or nothing, for one that names a component already expanded on this chain.
    private mutating func detached(_ site: Site, chain: Set<String>) -> Outcome {
        guard let refNode = SlotJSON.node(from: .dictionary(site.node)), case let .ref(data) = refNode.kind
        else { return .keep }
        if chain.contains(data.ref) {
            return .drop
        }
        var expanded = EditableDocument.removingInstances(
            of: components,
            from: PenRefExpander.expandInstanceLevel(
                refNode: refNode, registry: registry, cache: cache, expandingNestedInstancesOf: components
            )
        )
        let outer = rekeys
        rekeys = []
        expanded = detachingFills(within: expanded, chain: chain.union([data.ref]))
        let inner = rekeys
        rekeys = outer
        let plan = SubtreeIDPlan.detaching(expanded, refID: site.address, replica: replica, avoiding: taken)
        taken.formUnion(plan.ids)
        let fillIDs = SubtreeIDPlan.detachingFills(
            in: expanded, refID: site.address, replica: replica, avoiding: taken, holding: &held
        )
        taken.formUnion(fillIDs.ids.values)
        let idMapping = plan.replacements.merging(fillIDs.addresses) { first, _ in first }
        var copy = SlotJSON.applyingFillRenames(fillIDs.ids, to: plan.applied(to: expanded))
        // A repoint wrote no id, so its replacement keeps the one the detach derived.
        if site.replaces, !site.repoints {
            copy = PenNode(id: site.id, common: copy.common, kind: copy.kind, extras: copy.extras)
        }
        if chain.isEmpty {
            // The node a replacement stands for goes on answering to its id.
            recordEnds(
                of: site, expanded: expanded, idMapping: idMapping, root: site.replaces ? site.id : copy.id
            )
        }
        let written = site.writtenID ?? site.id
        var rekey = DetachRekey(
            refID: written, pathID: site.id,
            rootID: site.replaces ? written : plan.replacements[expanded.id] ?? copy.id, data: data,
            endMapping: EditableDocument.endMapping(of: expanded, refID: site.id, idMapping: idMapping),
            resolver: PenRefExpander.resolveChain(of: data.ref, registry: registry, visited: [], loops: cache.loops)
                .map { cache.resolver(for: data.ref, component: $0.0, registry: registry) }
        )
        rekey.inner = inner
        rekey.expandedInTurn = components
        // No key from outside reaches into what a repoint showed: only those naming the
        // repointed node move, to the copy.
        if let position = site.position {
            repointed.append(Repointed(position: position, replacementID: copy.id))
        } else {
            rekeys.append(rekey)
        }
        // Encoding a node the model holds never fails.
        guard let replacement = try? SlotJSON.json(of: copy) else { return .keep }
        return .replace(replacement)
    }

    /// Adds the end mapping of one detached instance, its addresses under its site's base.
    private mutating func recordEnds(of site: Site, expanded: PenNode, idMapping: [String: String], root: String) {
        let derivedRoot = idMapping[expanded.id]
        for (from, to) in EditableDocument.endMapping(of: expanded, refID: site.id, idMapping: idMapping) {
            // A replacement's root keeps the replaced node's id, so its address holds.
            let renamed = site.replaces && to == derivedRoot ? root : to
            guard renamed != from else { continue }
            endMapping[site.base + from] = site.base + renamed
        }
    }

    /// ``detachingFills(within:)``, carrying the chain.
    private mutating func detachingFills(within node: PenNode, chain: Set<String>) -> PenNode {
        PenTreeRewrite.rewrite(node, context: ()) { current, _ in
            guard case var .ref(data) = current.kind, var descendants = data.descendants else {
                return .descend(current, ())
            }
            var changed = false
            let map = descendants.mapValues(\.properties)
            for key in descendants.keys.sorted() {
                guard var entry = descendants[key]?.properties, applying(data.ref, key, map) else { continue }
                var repoint: RepointReplacement?
                if let target = RepointReplacement.target(of: entry), components.contains(target) {
                    let host = PenNode(id: current.id, common: current.common, kind: .ref(data), extras: current.extras)
                    repoint = RepointReplacement(key: key, of: host, registry: registry, cache: cache)
                    entry = repoint?.entry ?? entry
                }
                var found: [String] = []
                let rewritten = detaching(
                    entry: entry, key: key, base: "\(current.id)\(NodeAddress.separator)",
                    position: repoint?.position, chain: chain, found: &found
                )
                guard !found.isEmpty else { continue }
                for consumed in repoint?.consumed ?? [] {
                    descendants[consumed] = nil
                }
                descendants[key] = rewritten.map(PenDescendantOverride.init(properties:))
                changed = true
            }
            guard changed else { return .descend(current, ()) }
            data.descendants = descendants.isEmpty ? nil : descendants
            return .keep(PenNode(id: current.id, common: current.common, kind: .ref(data), extras: current.extras))
        } ?? node
    }

    // MARK: - Walking

    /// Whether to walk one key of the `descendants` map written on an instance of the
    /// component `ref` names: `(ref, key, map)`.
    typealias KeyFilter = (String, String, [String: [String: AnyCodable]]) -> Bool

    /// The repoint under one key of an instance's JSON that a walk reads as an instance,
    /// or `nil`: `(instance, key)`.
    typealias Repoints = ([String: AnyCodable], String) -> RepointReplacement?

    /// Walks one `descendants` entry, handing each instance of `components` it writes to
    /// `outcome`, which answers what becomes of it.
    ///
    /// An entry's key names the node it overrides from the ref inward (`Pin`, `row/Pin`),
    /// so what it writes answers to the ref's base plus every step of the key but the
    /// last. An entry replacing that node with a `type: ref` is itself an instance, named
    /// by the key's last step; an entry holding `children` is a fill — a replacement
    /// frame's children included — walked as ``visit(_:base:components:_:)`` walks one.
    ///
    /// - Parameters:
    ///   - entry: The entry's raw properties.
    ///   - key: Its key.
    ///   - base: The expanded-id prefix the ref's own nodes answer to.
    ///   - components: The components whose instances `outcome` sees.
    ///   - applies: Which entries of a filled instance's own map to walk; every one by
    ///     default. Those left out stay as written.
    ///   - outcome: Answers what becomes of an instance.
    /// - Returns: The entry with the replacements made, or `nil` for a replacement
    ///   `outcome` drops.
    static func visit(
        entry: [String: AnyCodable],
        key: String,
        base: String,
        components: Set<String>,
        applies: KeyFilter = { _, _, _ in true },
        position: [String]? = nil,
        repoints: Repoints,
        _ outcome: (Site) -> Outcome
    ) -> [String: AnyCodable]? {
        let separator = String(NodeAddress.separator)
        var steps = key.split(separator: NodeAddress.separator, omittingEmptySubsequences: false).map(String.init)
        let last = steps.removeLast()
        let entryBase = base + steps.map { $0 + separator }.joined()

        guard SlotJSON.isRef(entry) else {
            guard let fill = SlotJSON.children(of: entry) else { return entry }
            var rewritten = entry
            rewritten[SlotJSON.childrenKey] = .array(
                visit(fill, base: entryBase, components: components, applies: applies, repoints: repoints, outcome)
            )
            return rewritten
        }
        // The expansion gives a replacement the replaced node's id, so that is the id it
        // answers to; the entry keeps whatever id it was written with.
        var node = entry
        node[SlotJSON.idKey] = .string(last)
        let result: [String: AnyCodable]
        if case let .string(ref)? = entry[refKey], components.contains(ref) {
            var written: String?
            if case let .string(id)? = entry[SlotJSON.idKey] {
                written = id
            }
            let site = Site(
                node: node, base: entryBase, id: last, replaces: true, writtenID: written, position: position
            )
            switch outcome(site) {
            case .keep: return entry
            case let .replace(.dictionary(replacement)): result = replacement
            case .replace: return entry
            case .drop: return nil
            }
        } else {
            result = visitingFills(
                of: node, base: entryBase + last + separator, components: components, applies: applies,
                repoints: repoints, outcome
            )
        }
        var restored = result
        if position == nil {
            restored[SlotJSON.idKey] = entry[SlotJSON.idKey]
        }
        return restored
    }

    /// Walks a fill's node JSONs, handing each instance of `components` to `outcome`,
    /// which answers what becomes of it.
    ///
    /// The walk descends the inline children of every node that is no instance, and the
    /// entries every other instance writes; it never descends an instance of
    /// `components`, whose own fills its detach expands.
    ///
    /// - Parameters:
    ///   - list: The node JSONs.
    ///   - base: The expanded-id prefix the list's nodes answer to.
    ///   - components: The components whose instances `outcome` sees.
    ///   - applies: Which entries of a filled instance's own map to walk.
    ///   - outcome: Answers what becomes of an instance.
    /// - Returns: The list with the replacements made.
    static func visit(
        _ list: [AnyCodable],
        base: String,
        components: Set<String>,
        applies: KeyFilter = { _, _, _ in true },
        repoints: Repoints,
        _ outcome: (Site) -> Outcome
    ) -> [AnyCodable] {
        var result: [AnyCodable] = []
        result.reserveCapacity(list.count)
        let separator = String(NodeAddress.separator)
        for value in list {
            guard case let .dictionary(node) = value, let id = SlotJSON.id(of: value) else {
                result.append(value)
                continue
            }
            if SlotJSON.isRef(node) {
                if case let .string(ref)? = node[refKey], components.contains(ref) {
                    switch outcome(Site(node: node, base: base, id: id, replaces: false)) {
                    case .keep: result.append(value)
                    case let .replace(replacement): result.append(replacement)
                    case .drop: break
                    }
                    continue
                }
                result.append(.dictionary(visitingFills(
                    of: node, base: base + id + separator, components: components, applies: applies,
                    repoints: repoints, outcome
                )))
            } else if let children = SlotJSON.children(of: node) {
                var rewritten = node
                rewritten[SlotJSON.childrenKey] = .array(
                    visit(children, base: base, components: components, applies: applies, repoints: repoints, outcome)
                )
                result.append(.dictionary(rewritten))
            } else {
                result.append(value)
            }
        }
        return result
    }

    /// An instance's JSON with the entries of its `descendants` that `applies` admits
    /// walked.
    private static func visitingFills(
        of node: [String: AnyCodable], base: String, components: Set<String>, applies: KeyFilter,
        repoints: Repoints, _ outcome: (Site) -> Outcome
    ) -> [String: AnyCodable] {
        guard case let .dictionary(map)? = node[SlotJSON.descendantsKey] else { return node }
        let entries = SlotFillLocation.descendantEntries(of: node)
        var rewritten = map
        var consumed: Set<String> = []
        for key in map.keys.sorted() {
            guard !consumed.contains(key), case let .dictionary(entry)? = map[key] else { continue }
            if case let .string(ref)? = node[refKey], !applies(ref, key, entries) {
                continue
            }
            let repoint = repoints(node, key)
            for inside in repoint?.consumed ?? [] {
                consumed.insert(inside)
                rewritten[inside] = nil
            }
            rewritten[key] = visit(
                entry: repoint?.entry ?? entry, key: key, base: base, components: components, applies: applies,
                position: repoint?.position, repoints: repoints, outcome
            ).map(AnyCodable.dictionary)
        }
        var result = node
        result[SlotJSON.descendantsKey] = .dictionary(rewritten)
        return result
    }
}
