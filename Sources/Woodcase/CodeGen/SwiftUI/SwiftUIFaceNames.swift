//
//  SwiftUIFaceNames.swift
//  Woodcase
//

/// What the properties and the nested style of one drawn variant are called.
///
/// A plain component draws one default, so its face is `face` and its style `Style`. A
/// variants set draws one resting variant per case of its dispatch, each with its own face
/// and state faces, so a variant's are named by its ``prefix``: `largeFace`,
/// `largeHoverFace`, `LargeStyle`.
struct SwiftUIFaceNames: Friendly {
    /// The variant's name as a lower-camel-case identifier; empty for a plain component.
    var prefix = ""

    /// The property that draws the resting state.
    var face: String {
        prefix.isEmpty ? "face" : prefix + "Face"
    }

    /// The nested struct that draws the states of a styled control.
    var style: String {
        prefix.isEmpty ? "Style" : prefix.prefix(1).uppercased() + prefix.dropFirst() + "Style"
    }

    /// The property that draws a state's frame, given as a ``SwiftUIControl/Face`` names it
    /// (`hoverFace`).
    func stateFace(_ property: String) -> String {
        prefix.isEmpty ? property : prefix + property.prefix(1).uppercased() + property.dropFirst()
    }

    /// `name` as a face property of this variant, or unchanged when it is a member of the
    /// view (`variant`, `text`).
    func member(_ name: String) -> String {
        if name == "face" {
            return face
        }
        return name.hasSuffix("Face") ? stateFace(name) : name
    }
}
