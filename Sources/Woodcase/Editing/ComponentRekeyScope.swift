//
//  ComponentRekeyScope.swift
//  Woodcase
//

import Foundation

/// Which `ref`s of a document reach one component, and so whose keys a ``ComponentRekey``
/// of it moves.
struct ComponentRekeyScope: Friendly {
    /// The component and every reusable `ref` whose chain passes through it: a `ref`
    /// naming one of these places the component.
    var names: Set<String>

    /// The ids of the instances that place the component, stored or written by an
    /// override.
    var instances: Set<String>
}
