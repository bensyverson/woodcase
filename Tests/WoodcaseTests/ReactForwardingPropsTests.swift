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
        #expect(!screen.contains("<Card buttonLabel=\"Buy\""), "Over1 also recolors the label, which no prop carries")
        #expect(screen.contains("<Panel panelLabel=\"Pay\""))
        #expect(screen.contains("<Shelf tagLabel=\"New\""))
    }

    @Test("An override that changes nothing in the nested component is a tag, as in SwiftUI")
    func nestedNoOpsAreTags() throws {
        let screen = try Self.content("pages/Screen.tsx")
        // Quiet moves a laid-out node and Settled writes what the nested instance already says:
        // of the four calls those two and Plain, Custom and Default are; Hinted, and Over1 (a fill the
        // label's text prop does not carry), are copies.
        #expect(screen.matches(of: /<Card[ \n]/).count == 4)
    }

    @Test("An override that changes the nested node is still inlined")
    func nestedChangeStillInlines() throws {
        let screen = try Self.content("pages/Screen.tsx")
        #expect(screen.components(separatedBy: "Customized from: Card").count - 1 == 2)
        #expect(screen.contains("#FF0000"), "the fill on a forwarded key is kept, not dropped")
    }
}
