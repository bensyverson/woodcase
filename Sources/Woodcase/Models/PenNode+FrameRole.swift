//
//  PenNode+FrameRole.swift
//  Woodcase
//

import Foundation

public extension PenNode.FrameData {
    /// Which of the format's two frame-shaped types a payload is.
    ///
    /// A `variants` node has a frame's properties and lays out and draws as one; what
    /// sets it apart is that a `ref` to it draws one of its variants. The role is the
    /// node's `type`, not a key of its own.
    enum Role: String, Friendly, CaseIterable {
        /// `type: "frame"`.
        case frame

        /// `type: "variants"`: a component's variants (format 2.25).
        case variants
    }

    /// The payload in a role: a codec that reads the payload alone cannot tell the two
    /// apart, since the role is the node's `type`.
    ///
    /// - Parameter role: The role.
    /// - Returns: The payload.
    internal func inRole(_ role: Role) -> Self {
        var result = self
        result.role = role
        return result
    }
}
