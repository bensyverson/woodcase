//
//  ComponentChoiceOptions.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Woodcase

/// `--detach` and `--move-components`, the two answers a delete takes about components
/// still used elsewhere; neither refuses it.
struct ComponentChoiceOptions: ParsableArguments {
    @Flag(
        name: .long,
        help: "Turn every instance left elsewhere, of what is deleted, into a standalone copy."
    )
    var detach: Bool = false

    @Flag(
        name: .customLong("move-components"),
        help: "First move the components still used elsewhere to the top level of the first page left."
    )
    var moveComponents: Bool = false

    func validate() throws {
        guard !(detach && moveComponents) else {
            throw ValidationError("--detach and --move-components are two answers to one question; give one.")
        }
    }

    /// The choice the flags make.
    var choice: ComponentDisposition {
        if detach {
            return .detach
        }
        return moveComponents ? .move : .refuse
    }
}
