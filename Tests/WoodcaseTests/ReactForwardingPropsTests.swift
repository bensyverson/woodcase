//
//  ReactForwardingPropsTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// React emission of props that forward into a nested instance. React does not declare
/// `@field` props, so a forward to one is declined with it.
struct ReactForwardingPropsTests {
    private static func content(_ suffix: String) throws -> String {
        let document = try SwiftUIFixtures.document("codegen-forwarding-props")
        let result = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        return try #require(result.files.first { $0.path.hasSuffix(suffix) }).content
    }

    @Test("The component declares the forwarding prop and passes it to the nested tag")
    func bodyForwards() throws {
        let card = try Self.content("components/Card.tsx")
        #expect(card.contains("buttonLabel?: string;"))
        #expect(card.contains("<ActionButton hint=\"soon\" label={buttonLabel}"))
    }

    @Test("A forward to a prop React declines is declined")
    func declined() throws {
        let card = try Self.content("components/Card.tsx")
        #expect(!card.contains("buttonTint"))
        #expect(!card.contains("buttonNote"))
    }

    @Test("Two levels forward through each component")
    func twoLevels() throws {
        #expect(try Self.content("components/Panel.tsx").contains("<Card buttonLabel={panelLabel}"))
    }

    @Test("A set-typed nested ref forwards to the set's prop")
    func setTyped() throws {
        let shelf = try Self.content("components/Shelf.tsx")
        #expect(shelf.contains("label={tagLabel}"))
    }

    @Test("An instance's override of a nested prop is a tag")
    func instanceIsATag() throws {
        let screen = try Self.content("pages/Screen.tsx")
        #expect(screen.contains("<Card buttonLabel=\"Buy\""))
        #expect(screen.contains("<Panel panelLabel=\"Pay\""))
        #expect(screen.contains("<Shelf tagLabel=\"New\""))
    }
}
