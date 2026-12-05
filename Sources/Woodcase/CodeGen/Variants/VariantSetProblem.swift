//
//  VariantSetProblem.swift
//  Woodcase
//

/// Something about a variants set that code generation leaves out or reads differently
/// from what the file says; the emitter that opts in reports it as a warning.
public struct VariantSetProblem: Friendly {
    /// Creates a problem.
    public init(nodeID: String, message: String) {
        self.nodeID = nodeID
        self.message = message
    }

    /// The node the problem is about: the set, or one of its variants.
    public var nodeID: String

    /// What was left out or read differently, and why.
    public var message: String
}
