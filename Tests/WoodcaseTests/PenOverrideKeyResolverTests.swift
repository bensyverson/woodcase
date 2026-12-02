//
//  PenOverrideKeyResolverTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Pins ``PenOverrideKeyResolver`` to the keys Pen itself keeps.
///
/// Pen 0.3.22 keeps a `descendants` key only in one spelling per node, and drops every
/// other (the `.pen-saved.pen` fixtures, written by `scripts/pen-oracle`). So the
/// resolver must answer exactly the keys that survive Pen's save.
struct PenOverrideKeyResolverTests {
    private static func resolver(_ component: String, in fixture: String) throws -> PenOverrideKeyResolver {
        let registry = try SlotOverrideKeyCases.registry(of: fixture)
        var root = try #require(registry[component])
        // An alias component places the component it names.
        while case let .ref(data) = root.kind {
            root = try #require(registry[data.ref])
        }
        return PenOverrideKeyResolver(component: root, registry: registry)
    }

    @Test("Each fixture yields a case for every artboard", arguments: SlotOverrideKeyCases.fixtures)
    func everyArtboardIsACase(fixture: String) throws {
        let names = try SlotOverrideKeyCases.cases(in: fixture).map(\.artboard)
        #expect(try names == SlotOverrideKeyCases.artboards(in: fixture))
        #expect(names.count >= 22)
    }

    @Test("A key resolves exactly when Pen's save keeps it", arguments: try SlotOverrideKeyCases.all())
    func resolvesWhatPenKeeps(_ instance: SlotOverrideKeyCases.Case) throws {
        let resolver = try Self.resolver(instance.component, in: instance.fixture)

        for key in instance.authored {
            let target = resolver.target(of: key)
            #expect((target != nil) == instance.saved.contains(key), "\(key)")
            if let target {
                #expect(target.canonicalKey == key)
            }
        }
    }

    @Test("A node the component writes into a nested slot is slot content; a nested component's own is not")
    func sites() throws {
        let scr01 = try Self.resolver("Scr01", in: SlotOverrideKeysSnapshotTests.fixture)
        let scr03 = try Self.resolver("Scr03", in: SlotOverrideKeysSnapshotTests.fixture)

        #expect(scr01.target(of: "Ins0A") == .init(canonicalKey: "Ins0A", site: .component))
        #expect(scr01.target(of: "Inj1") == .init(canonicalKey: "Inj1", site: .slotContent))
        #expect(scr01.target(of: "Ins0A/Pln01") == .init(canonicalKey: "Ins0A/Pln01", site: .nested))
        #expect(scr01.target(of: "InsB/Hole2") == .init(canonicalKey: "InsB/Hole2", site: .nested))
        #expect(scr03.target(of: "Mid01/Ins2A/Inj2") == .init(canonicalKey: "Mid01/Ins2A/Inj2", site: .nested))
    }

    @Test("A component root, and a key naming nothing, resolve to nothing")
    func rootAndMisses() throws {
        let scr01 = try Self.resolver("Scr01", in: SlotOverrideKeysSnapshotTests.fixture)

        #expect(scr01.target(of: "Scr01") == nil)
        #expect(scr01.target(of: "Ins0A/Slot1") == nil)
        #expect(scr01.target(of: "NoSuch") == nil)
        #expect(scr01.target(of: "Ins0A/NoSuch") == nil)
        #expect(scr01.target(of: "") == nil)
    }

    @Test("A path below the last node the component's expansion holds is spelled from that node's key")
    func pathsBelowAKnownNodeKeepItsKey() throws {
        let scr01 = try Self.resolver("Scr01", in: SlotOverrideKeysSnapshotTests.fixture)

        // Such as a path into a nested `ref` the instance repoints.
        #expect(scr01.penKey(forPath: "Ins0A/InsB/Other") == "InsB/Other")
        #expect(scr01.penKey(forPath: "Ins0A/Inj1") == "Inj1")
        #expect(scr01.penKey(forPath: "Nowhere/Inj1") == "Nowhere/Inj1")
    }
}
