//
//  EditableDocument+DetachKeyMoving.swift
//  Woodcase
//

import Foundation

/// How one `descendants` map, and every one written inside a raw .pen value, takes the
/// keys a run of detaches moves (``EditableDocument/refsRekeyedFromOutside(by:fills:besides:)``).
extension EditableDocument {
    /// Component id → component, materialized only for a document that repoints.
    private func components(for reader: DetachRekeyReader) -> [String: PenNode] {
        let registry = reader.registry ?? materializedComponents()
        reader.registry = registry
        return registry
    }

    /// A raw .pen value with the keys of every `ref` written inside it moved.
    func rekeying(_ value: AnyCodable, by rekeys: [DetachRekey], reading reader: DetachRekeyReader) -> AnyCodable {
        switch value {
        case let .array(items):
            return .array(items.map { rekeying($0, by: rekeys, reading: reader) })
        case let .dictionary(object):
            var result = object.mapValues { rekeying($0, by: rekeys, reading: reader) }
            guard SlotJSON.isRef(object), case let .string(name)? = object[PenNodePatcher.refKey],
                  case let .dictionary(descendants)? = object[SlotJSON.descendantsKey],
                  let host = SlotJSON.node(from: value)
            else { return .dictionary(result) }
            let map = descendants.compactMapValues { entry -> [String: AnyCodable]? in
                if case let .dictionary(properties) = entry {
                    properties
                } else {
                    nil
                }
            }
            let moved = rekeying(map, of: host, by: rekeys, reading: reader) {
                appliesFillKey($0, among: map, onInstanceOf: name)
            }
            result[SlotJSON.descendantsKey] = .dictionary(moved.mapValues(AnyCodable.dictionary))
            return .dictionary(result)
        default:
            return value
        }
    }

    /// The id a repoint's replacement takes: its own, as every node of a .pen file has,
    /// derived from the entry as a detach derives its ids.
    private func replacementID(for key: String, of hostID: String, reading reader: DetachRekeyReader) -> String {
        let address = hostID + String(NodeAddress.separator) + key
        let stand = PenNode(id: address, common: .init(), kind: .frame(.init()))
        return SubtreeIDPlan.detaching(stand, refID: address, replica: crdtDocument?.peerID, avoiding: reader.taken)
            .applied(to: stand).id
    }

    /// One `descendants` map with its keys moved, those `applies` rejects left as written.
    ///
    /// An entry that repoints a `ref` the detach turns into plain nodes has nothing left
    /// to repoint, so it becomes the replacement that draws the same
    /// (``RepointReplacement``).
    func rekeying(
        _ map: [String: [String: AnyCodable]], of host: PenNode, by rekeys: [DetachRekey],
        reading reader: DetachRekeyReader, applies: (String) -> Bool
    ) -> [String: [String: AnyCodable]] {
        guard case let .ref(data) = host.kind else { return map }
        let reaching = rekeys.filter { $0.reach.contains(data.ref) }
        let outside = { (key: String) in reaching.reduce(key) { $1.renaming($0) } }
        let detaching = { (key: String) in outside(reader.renamingComponents(key, ofInstanceOf: data.ref)) }
        let renamed = { (key: String) in
            let own = reader.renamingComponents(key, ofInstanceOf: data.ref)
            return RepointMove.moving(own, ofInstanceOf: data.ref, by: reader.moves, renaming: outside) ?? outside(own)
        }
        var remaining = map
        var result: [String: [String: AnyCodable]] = [:]
        for key in map.keys.sorted() where !reaching.isEmpty || !reader.moves.isEmpty {
            guard remaining[key] != nil, applies(key),
                  let target = map[key].flatMap(RepointReplacement.target(of:)),
                  let repoint = RepointReplacement(
                      key: key, of: Self.host(host, holding: map, below: key),
                      registry: components(for: reader), cache: reader.cache
                  )
            else { continue }
            let steps = key.split(separator: NodeAddress.separator).map(String.init)
            let stranded = RepointMove.strands(
                repointOf: target, under: reader.renamingComponents(key, ofInstanceOf: data.ref),
                ofInstanceOf: data.ref, in: reader.moves
            )
            let detached = stranded || reaching.contains { rekey in
                steps.last == rekey.refID
                    || (steps.contains(rekey.refID) && rekey.expandedInTurn.contains(repoint.previous))
            }
            guard detached else { continue }
            // Derived from the key before any repoint under it moves it, so that every
            // reading derives the same id.
            let id = replacementID(for: detaching(key), of: host.id, reading: reader)
            let out = FillInstanceDetacher.Repointed(position: repoint.position, replacementID: id)
            if let storedIn = reader.storedIn {
                reader.found += repointMoves(of: out, storedIn: storedIn)
            } else {
                reader.foundOutside.append(out)
            }
            var replacement: [String: AnyCodable] = repoint.entry
            if case let .dictionary(inside) = rekeying(.dictionary(repoint.entry), by: rekeys, reading: reader) {
                replacement = inside
            }
            replacement[SlotJSON.idKey] = .string(id)
            for taken in repoint.consumed + [key] {
                remaining[taken] = nil
            }
            result[renamed(key)] = replacement
        }
        for (key, entry) in remaining.sorted(by: { $0.key < $1.key }) {
            guard applies(key) else {
                result[key] = entry
                continue
            }
            result[renamed(key)] = entry.mapValues { rekeying($0, by: rekeys, reading: reader) }
        }
        return result
    }

    /// A `ref` with the entries below one key replaced by those a map holds there, which
    /// a repoint at that key takes into its replacement.
    private static func host(
        _ host: PenNode, holding map: [String: [String: AnyCodable]], below key: String
    ) -> PenNode {
        guard case var .ref(data) = host.kind else { return host }
        let prefix = key + String(NodeAddress.separator)
        var descendants = (data.descendants ?? [:]).filter { !$0.key.hasPrefix(prefix) }
        for (inside, entry) in map where inside.hasPrefix(prefix) {
            descendants[inside] = PenDescendantOverride(properties: entry)
        }
        data.descendants = descendants
        return PenNode(id: host.id, common: host.common, kind: .ref(data), extras: host.extras)
    }
}
