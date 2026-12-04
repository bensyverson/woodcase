//
//  RepointReplacement.swift
//  Woodcase
//

import Foundation

/// A `descendants` entry that repoints a nested `ref` — one that writes `ref` and no
/// `type` — rewritten as the replacement that draws the same: the nested `ref` as the
/// expansion would place it, in full, under the entry's own key.
///
/// A repoint says only which component to place, and leaves the rest to the `ref` it is
/// written over. So when that `ref` is detached, or the component the entry names is
/// removed, the entry has to say everything itself.
struct RepointReplacement: Friendly {
    /// The replacement entry, its `id` the key's last step until it is given its own. The entries below the key
    /// are its own `descendants`.
    var entry: [String: AnyCodable]

    /// The component the nested `ref` placed before the repoint.
    var previous: String

    /// The keys of the map that are now inside ``entry``.
    var consumed: [String]

    /// The steps a key from outside ends in when it names the repointed node: the
    /// instance, then Pen's key for the node on an instance of the component it places
    /// (``RepointMove/position``).
    var position: [String]

    /// The component an entry repoints a nested `ref` at, or `nil` for any other entry.
    static func target(of entry: [String: AnyCodable]) -> String? {
        guard entry[PenDescendantOverride.typeKey] == nil, case let .string(ref)? = entry[PenNodePatcher.refKey]
        else { return nil }
        return ref
    }

    /// Reads one repoint.
    ///
    /// - Parameters:
    ///   - key: The entry's key in the instance's map.
    ///   - host: The instance whose map holds it.
    ///   - registry: Component id → component.
    ///   - cache: The override-key resolvers built so far.
    /// - Returns: The replacement, or `nil` when the entry repoints nothing: it is no
    ///   repoint, or the node under its key is not a `ref`.
    init?(
        key: String, of host: PenNode, registry: [String: PenNode], cache: PenRefExpander.ResolverCache
    ) {
        guard case let .ref(data) = host.kind, let entry = data.descendants?[key]?.properties,
              Self.target(of: entry) != nil,
              let (component, _) = PenRefExpander.resolveChain(
                  of: data.ref, registry: registry, visited: [], loops: cache.loops
              )
        else { return nil }
        let resolver = cache.resolver(for: data.ref, component: component, registry: registry)
        let path = resolver.path(forKey: key) ?? key
        let below = key + String(NodeAddress.separator)
        var rest = data
        // The expansion applies a path into the repointed component only where the
        // repoint's key is one step, and drops it under a longer one.
        let consumed = key.contains(NodeAddress.separator)
            ? [] : (rest.descendants ?? [:]).keys.filter { $0.hasPrefix(below) }.sorted()
        for removed in consumed + [key] {
            rest.descendants?[removed] = nil
        }
        let bare = PenNode(id: host.id, common: host.common, kind: .ref(rest), extras: host.extras)
        guard let nested = Self.nestedRef(at: path, in: bare, registry: registry, cache: cache),
              case let .ref(before) = nested.kind,
              let last = key.split(separator: NodeAddress.separator).last.map(String.init)
        else { return nil }

        let patched = PenNodePatcher.applyOverride(to: nested, override: PenDescendantOverride(properties: entry))
        guard case var .dictionary(written)? = try? SlotJSON.json(of: patched) else { return nil }
        written[SlotJSON.idKey] = .string(last)
        var own: [String: AnyCodable] = if case let .dictionary(map)? = written[SlotJSON.descendantsKey] {
            map
        } else {
            [:]
        }
        for inside in consumed {
            own[String(inside.dropFirst(below.count))] = data.descendants?[inside].map { .dictionary($0.properties) }
        }
        written[SlotJSON.descendantsKey] = own.isEmpty ? nil : .dictionary(own)
        self.entry = written
        previous = before.ref
        self.consumed = consumed
        let parent = path.lastIndex(of: NodeAddress.separator).map { resolver.penKey(forPath: String(path[..<$0])) }
        position = [host.id] + (parent?.split(separator: NodeAddress.separator).map(String.init) ?? []) + [last]
    }

    /// The `ref` at an expansion path below an instance, as the expansion holds it just
    /// before expanding it, under the instance's prefixed id.
    private static func nestedRef(
        at path: String, in host: PenNode, registry: [String: PenNode], cache: PenRefExpander.ResolverCache
    ) -> PenNode? {
        var instance = host
        var visited: Set<String> = []
        for step in path.split(separator: NodeAddress.separator) {
            guard case let .ref(data) = instance.kind,
                  let prepared = PenRefExpander.prepareInstance(
                      refNode: instance, refData: data, registry: registry, visited: visited, cache: cache
                  )
            else { return nil }
            let id = instance.id + String(NodeAddress.separator) + step
            var pending = [prepared.node]
            var found: PenNode?
            while found == nil, let next = pending.popLast() {
                if next.id == id {
                    found = next
                }
                pending.append(contentsOf: next.kind.inlineChildren)
            }
            guard let found else { return nil }
            instance = found
            visited = prepared.chainVisited
        }
        guard case .ref = instance.kind else { return nil }
        return instance
    }
}
