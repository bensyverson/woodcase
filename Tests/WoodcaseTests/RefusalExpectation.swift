//
//  RefusalExpectation.swift
//  WoodcaseTests
//

import Testing
@testable import Woodcase

/// Expects a planner to refuse for one reason, told apart by its error code.
@MainActor
func expectRefusal(
    _ code: String, sourceLocation: SourceLocation = #_sourceLocation, _ body: () throws -> some Any
) {
    #expect(sourceLocation: sourceLocation) {
        _ = try body()
    } throws: { error in
        (error as? EditRefusal)?.errorCode == code || (error as? EditingError)?.code == code
    }
}
