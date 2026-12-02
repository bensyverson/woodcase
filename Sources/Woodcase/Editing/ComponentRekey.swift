//
//  ComponentRekey.swift
//  Woodcase
//

import Foundation

/// The new ids a detach gives the nodes of a reusable `ref` that stays a component, and
/// how they move every key and connector end that reached the old ones through it.
///
/// The nodes were the ones the ref's chain cloned from another component; afterward
/// they are the ref's own, under ids of their own. A key of an instance of it, or one
/// that steps into such an instance, names them by the new ids.
struct ComponentRekey: Friendly {
    /// The component that keeps its id.
    var componentID: String

    /// Expansion path below the component → the new id of the node there.
    var renames: [String: String]

    /// Reads a detach's end mapping, which spells each node under the ref's id.
    ///
    /// - Parameters:
    ///   - componentID: The ref being detached.
    ///   - endMapping: Expanded id or instance path → new id.
    init(componentID: String, endMapping: [String: String]) {
        self.componentID = componentID
        let prefix = componentID + String(NodeAddress.separator)
        var renames: [String: String] = [:]
        for (expanded, id) in endMapping where expanded.hasPrefix(prefix) && id != componentID {
            renames[String(expanded.dropFirst(prefix.count))] = id
        }
        self.renames = renames
    }

    /// A key or a connector end's path, its steps below the component renamed.
    ///
    /// - Parameters:
    ///   - path: The steps, joined by `/`.
    ///   - inside: Whether the path starts inside an instance of the component, as a key
    ///     of such an instance's own map does.
    ///   - instances: The ids of the instances that place the component; the steps
    ///     after one of them are inside it.
    /// - Returns: The path, unchanged when no step of it is inside the component.
    func renaming(_ path: String, inside: Bool, instances: Set<String>) -> String {
        let separator = String(NodeAddress.separator)
        let steps = path.split(separator: NodeAddress.separator, omittingEmptySubsequences: false).map(String.init)
        let entry: Int? = inside ? 0 : steps.firstIndex(where: instances.contains).map { $0 + 1 }
        guard let start = entry, start < steps.count else { return path }
        let renamed = StructuralEditPlan(operations: [], renamedIDs: renames)
            .renamed(steps[start...].joined(separator: separator))
        return (steps[..<start] + [renamed]).joined(separator: separator)
    }
}
