//
//  ReactEmitterImagePropTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An image prop typed from the instances (`codegen-prop-fields.pen`'s `thumbnail`, on a
/// gray rectangle) keeps the component's own paint and lays the image over it when passed;
/// the props React cannot read (icon, `@fill`, root) are not declared.
struct ReactEmitterImagePropTests {
    private static func row() throws -> String {
        let document = try SwiftUIFixtures.document("codegen-prop-fields")
        let result = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        return try #require(result.files.first { $0.path.hasSuffix("components/Row.tsx") }).content
    }

    @Test("The component's own color stays, the passed image is laid over it")
    func imageOverColor() throws {
        let row = try Self.row()
        #expect(row.contains("backgroundColor: \"#CCCCCC\""))
        #expect(row.contains("backgroundImage: thumbnail ? `url('${thumbnail}')` : undefined"))
        #expect(row.contains("thumbnail?: string;"))
        #expect(!row.contains("thumbnail = "))
    }

    @Test("Only the props React's body reads are declared")
    func declared() throws {
        let row = try Self.row()
        #expect(row.contains("score?: string;"))
        for name in ["icon", "iconTint", "scoreTint", "background"] {
            #expect(!row.contains("\(name)?:"), "\(name)")
        }
    }
}
