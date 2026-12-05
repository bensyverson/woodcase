//
//  InstanceOverridesNestedNoOpTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An override keyed by an ID path that changes nothing in the nested component is not
/// unmapped (`codegen-forwarding-props.pen`: `Quiet1` moves a laid-out node, `Same2` writes
/// what the nested instance already says), and the SwiftUI call is a call.
struct InstanceOverridesNestedNoOpTests {
    private static func overrides(of id: String, nested: Bool = true) throws -> InstanceOverrides {
        let document = try SwiftUIFixtures.document("codegen-forwarding-props")
        let card = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Crd01" })
        let screen = try #require(document.firstPageChildren.first { $0.id == "Scr01" })
        let ref = try #require(screen.kind.inlineChildrenIfPresent?.first { $0.id == id })
        guard case let .ref(data) = ref.kind else { throw NestedNoOpError.notARef }
        return InstanceOverrides(
            of: data, metadata: ref.common.metadata, against: card, nested: nested ? NestedComponents(document: document) : .none
        )
    }

    @Test("An x and y on a node the nested component lays out change nothing")
    func inFlowPosition() throws {
        let overrides = try Self.overrides(of: "Quiet1")
        #expect(overrides.unmapped.isEmpty)
        #expect(overrides.arguments.isEmpty)
    }

    @Test("A value the nested instance's own override already writes changes nothing")
    func ownOverrideAppliedFirst() throws {
        #expect(try Self.overrides(of: "Same2").unmapped.isEmpty)
    }

    @Test("A value that changes the nested node is still unmapped")
    func changeIsUnmapped() throws {
        #expect(try Self.overrides(of: "Hint1").unmapped == ["Buy01/Nte01"])
    }

    @Test("Without the document's components an ID path cannot be judged and stays unmapped")
    func withoutComponents() throws {
        #expect(try Self.overrides(of: "Quiet1", nested: false).unmapped == ["Buy01/Lbl01"])
    }

    @Test("A SwiftUI instance with only no-op nested overrides is a call")
    func swiftUICall() throws {
        let screen = try #require(SwiftUIFixtures.emit("codegen-forwarding-props").files.first { $0.path.hasSuffix("Pages/Screen.swift") }).content
        // Plain, Default, Quiet and Settled are bare calls; Hinted alone is a copy.
        #expect(screen.components(separatedBy: "Card()").count - 1 == 4)
        #expect(screen.components(separatedBy: "woodcase: inlined from Card").count - 1 == 1)
    }
}

private enum NestedNoOpError: Error {
    case notARef
}
