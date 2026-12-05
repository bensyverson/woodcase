//
//  ComponentParameterForwardingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The editing verbs' reading of `codegen.props` walks through a nested instance by the
/// analyzer's rule: the parameter's node is the ID path, which is the key an `override`
/// writes under.
@MainActor
struct ComponentParameterForwardingTests {
    private static func parameters() throws -> [ComponentParameter] {
        let url = SwiftUIFixtures.directory.appendingPathComponent("codegen-forwarding-props.pen")
        return try EditableDocument(from: PenParser.parse(contentsOf: url)).parameters(ofComponent: "Crd01")
    }

    @Test("A parameter through a ref names the ID path, the field's property and the inner type")
    func throughARef() throws {
        let parameters = try Self.parameters()
        let label = try #require(parameters.first { $0.name == "buttonLabel" })
        #expect(label.nodeID == "Buy01/Lbl01")
        #expect(label.property == "kind.content")
        #expect(label.type == .string)
        let tint = try #require(parameters.first { $0.name == "buttonTint" })
        #expect(tint.nodeID == "Buy01/Lbl01")
        #expect(tint.property == "kind.fills")
        #expect(tint.type == .color)
    }

    @Test("A parameter through a ref to a node with no inner prop is reported unresolved")
    func noInnerProp() throws {
        let hint = try #require(Self.parameters().first { $0.name == "buttonNote" })
        #expect(hint.nodeID == nil)
    }
}
