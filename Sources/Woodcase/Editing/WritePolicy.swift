//
//  WritePolicy.swift
//  Woodcase
//

import Foundation

/// Whose write ``EditableDocument/apply(_:)`` is judging, which decides whether the
/// guards against states an author must not make apply to it.
///
/// Those guards are the component-loop rule (``ComponentLoop``), the refusal to write
/// through a variants set, and the refusal to make a note or a browser reusable. The
/// guards that keep the store sound — a node that exists, a parent that can hold
/// children, an id nothing else uses — apply to every write.
enum WritePolicy: Friendly {
    /// An edit a person or an agent makes: every guard applies.
    case authored

    /// A replay toward a state that is already settled — an undo or a rollback returning
    /// to a state the document held, or a file merge taking what its writer's file holds,
    /// whose result was checked for component loops as a whole and whose steps may pass
    /// through one on the way. Refusing it would not unmake the state.
    case settled
}
