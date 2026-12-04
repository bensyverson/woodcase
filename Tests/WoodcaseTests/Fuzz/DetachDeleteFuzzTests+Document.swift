//
//  DetachDeleteFuzzTests+Document.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// The documents ``DetachDeleteFuzzTests`` runs over.
extension DetachDeleteFuzzTests {
    /// A small deterministic generator (SplitMix64).
    struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func below(_ count: Int) -> Int {
            Int(next() % UInt64(count))
        }

        mutating func chance(_ percent: Int) -> Bool {
            below(100) < percent
        }
    }

    static let componentCount = 7

    /// A key that reaches a text leaf drawn inside an instance of a component.
    struct LeafKey {
        /// The key on an instance of the component itself.
        var bare: String
        /// The key as the instance sits inside another component: Pen keys what a slot fill
        /// wrote by the instance that holds the slot.
        var outward: String
        /// Whether the key passes through a slot fill.
        var throughFill: Bool
    }

    /// A random document: components `K0…`, each placing earlier ones, some as aliases,
    /// some with a repoint, a replacement or a slot fill; some in a group; and page
    /// instances `U…` keyed through them.
    static func json(seed: UInt64) -> String {
        build(seed: seed).json
    }

    /// ``json(seed:)``, and whether a page instance of it holds a key through a slot fill.
    static func build(seed: UInt64) -> (json: String, keyThroughFill: Bool) {
        var keyThroughFill = false
        var rng = Generator(state: seed)
        var next = 0
        func fresh() -> String {
            next += 1
            return "N\(next)x"
        }
        var components: [String] = []
        var inGroup: [Bool] = []
        // Per component, the ids of its own children and which of them are instances: the
        // keys a repoint or a replacement on an instance of it may name.
        var ownIDs: [[String]] = []
        var ownRefs: [[String]] = []
        var isAlias: [Bool] = []
        // The ones among them that carry no repoint or replacement of their own, which a page instance
        // may repoint: a repoint onto a ref that repoints or replaces something itself is a shape the
        // delete does not keep yet (see DetachFuzzRegressionTests).
        var plainRefs: [[String]] = []
        // Per component, the key paths that reach a text leaf drawn inside an instance of
        // it, through nested instances and through the slot fills they write: what an
        // override on an instance of it may name.
        var keyPaths: [[LeafKey]] = []
        for index in 0 ..< componentCount {
            let leaf = fresh()
            var paths = [LeafKey(bare: leaf, outward: leaf, throughFill: false)]
            var children = ["{\"id\": \"\(leaf)\", \"type\": \"text\", \"content\": \"t\(index)\"}"]
            var ids = [leaf]
            var refs: [String] = []
            var plainIDs: [String] = []
            for _ in 0 ..< 1 + rng.below(3) where index > 0 {
                let targetIndex = rng.below(index)
                let target = "K\(targetIndex)"
                let id = fresh()
                ids.append(id)
                let plain = isAlias[targetIndex]
                // A repoint needs a nested instance of the target to repoint.
                let roll = rng.below(8)
                // Slot fills are the shape the keys reach through, so they come up more.
                var form = plain ? 0 : (roll < 5 ? roll : 2)
                // An override key is an id path, so no empty one is written: a target with no node to
                // name takes a plain instance instead.
                if form == 1, ownRefs[targetIndex].isEmpty {
                    form = 0
                }
                refs.append(id)
                switch form {
                case 0:
                    children.append("{\"id\": \"\(id)\", \"type\": \"ref\", \"ref\": \"\(target)\"}")
                    plainIDs.append(id)
                    paths += keyPaths[targetIndex].prefix(2).map {
                        LeafKey(bare: "\(id)/\($0.outward)", outward: "\(id)/\($0.outward)", throughFill: $0.throughFill)
                    }
                case 1:
                    // Earlier than the target, so the repoint closes no cycle.
                    let other = "K\(rng.below(max(targetIndex, 1)))"
                    let key = ownRefs[targetIndex][rng.below(ownRefs[targetIndex].count)]
                    children.append("""
                    {"id": "\(id)", "type": "ref", "ref": "\(target)", "descendants": {"\(key)": {"ref": "\(other)"}}}
                    """)
                case 2:
                    let otherIndex = rng.below(index)
                    let filled = fresh()
                    children.append("""
                    {"id": "\(id)", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
                      {"id": "\(filled)", "type": "ref", "ref": "K\(otherIndex)"}]}}}
                    """)
                    plainIDs.append(id)
                    // A key may start at the node a fill writes.
                    paths += keyPaths[otherIndex].prefix(2).map {
                        LeafKey(bare: "\(filled)/\($0.bare)", outward: "\(id)/\(filled)/\($0.bare)", throughFill: true)
                    }
                case 3:
                    children.append("""
                    {"id": "\(id)", "type": "ref", "ref": "\(target)", "descendants": {"\(ownIDs[targetIndex][rng.below(ownIDs[targetIndex].count)])": {"type": "frame", "id": "\(fresh())", "width": 7, "height": 7}}}
                    """)
                default:
                    children.append("{\"id\": \"\(id)\", \"type\": \"ref\", \"ref\": \"\(target)\", \"opacity\": 0.5}")
                    plainIDs.append(id)
                }
            }
            let alias = index > 0 && rng.chance(25)
            keyPaths.append(alias ? [] : paths)
            ownIDs.append(alias ? [] : ids)
            ownRefs.append(alias ? [] : refs)
            plainRefs.append(alias ? [] : plainIDs)
            isAlias.append(alias)
            if alias {
                components.append("{\"id\": \"K\(index)\", \"type\": \"ref\", \"reusable\": true, \"ref\": \"K\(rng.below(index))\"}")
            } else {
                components.append("""
                {"id": "K\(index)", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [\(children.joined(separator: ","))]}
                """)
            }
            inGroup.append(rng.chance(50))
        }
        let grouped = components.indices.filter { inGroup[$0] }.map { components[$0] }
        let loose = components.indices.filter { !inGroup[$0] }.map { components[$0] }
        var instances: [String] = []
        for index in 0 ..< 5 {
            let target = rng.below(componentCount)
            let id = "U\(index)"
            let paths = keyPaths[target]
            let otherIndex = rng.below(componentCount)
            let other = "K\(otherIndex)"
            switch rng.below(7) {
            case 1 where !paths.isEmpty:
                // A key through nested instances, and through the fills they write.
                let filled = paths.filter(\.throughFill)
                let picked = !filled.isEmpty && rng.chance(70) ? filled[rng.below(filled.count)] : paths[rng.below(paths.count)]
                let path = picked.bare
                keyThroughFill = keyThroughFill || picked.throughFill
                instances.append("""
                {"id": "\(id)", "type": "ref", "ref": "K\(target)", "descendants": {"\(path)": {"content": "O\(index)"}}}
                """)
            case 2 where target > 0 && !plainRefs[target].isEmpty:
                let key = plainRefs[target][rng.below(plainRefs[target].count)]
                instances.append("""
                {"id": "\(id)", "type": "ref", "ref": "K\(target)", "descendants": {"\(key)": {"ref": "K\(rng.below(target))"}}}
                """)
            case 3:
                // A fill on a page instance.
                instances.append("""
                {"id": "\(id)", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
                  {"id": "\(fresh())", "type": "ref", "ref": "\(other)"}]}}}
                """)
            case 4:
                let wrapped = fresh()
                instances.append("""
                {"id": "\(id)", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
                  {"id": "\(fresh())", "type": "frame", "width": 9, "height": 9, "children": [
                    {"id": "\(wrapped)", "type": "ref", "ref": "\(other)"}]}]}}}
                """)
            case 5 where !keyPaths[otherIndex].isEmpty:
                // A fill on a page instance whose own override reaches into the fill's instance.
                let path = keyPaths[otherIndex][0].bare
                instances.append("""
                {"id": "\(id)", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
                  {"id": "\(fresh())", "type": "ref", "ref": "K\(otherIndex)", "descendants": {"\(path)": {"content": "F\(index)"}}}]}}}
                """)
            default:
                instances.append("{\"id\": \"\(id)\", \"type\": \"ref\", \"ref\": \"K\(target)\"}")
            }
        }
        let json = """
        {"version": "2.26", "children": [
          {"id": "Box", "type": "frame", "reusable": true, "children": [
            {"id": "Hol", "type": "frame", "slot": [], "width": 100, "height": 40}]},
          \((loose + [
              "{\"id\": \"Grp\", \"type\": \"frame\", \"children\": [\(grouped.joined(separator: ","))]}",
          ] + instances).joined(separator: ",\n"))
        ]}
        """
        return (json, keyThroughFill)
    }
}
