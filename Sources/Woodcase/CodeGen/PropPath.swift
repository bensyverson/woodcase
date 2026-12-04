//
//  PropPath.swift
//  Woodcase
//

/// A `codegen.props` path as it is written: the run of child names that finds a node, and
/// an optional field of that node the prop reads.
///
/// `"Trailing/Score"` is the node, and the prop reads what the node offers first: a text
/// node's content, a shape's paint, an icon's glyph. A trailing `@field` picks another:
/// `"Trailing/Score@fill"` is the same text node's color, so one node can carry a `score`
/// and a `scoreTint`. An empty path, or one that is only a field (`"@fill"`), is the
/// component's own root. A node named like a selector wins: the whole path is tried as
/// names first (``ComponentAnalyzer/resolveDescendantPath(_:from:)``).
public struct PropPath: Friendly {
    /// A property of a node a prop can read, spelled as a `ref`'s override writes it.
    public enum Field: String, Friendly, CaseIterable {
        /// A text node's copy.
        case content
        /// A node's paints: a color, or an image.
        case fill
        /// An icon node's glyph name.
        case icon
    }

    /// The child names, `/`-separated, from the component's root; empty for the root.
    public var nodePath: String

    /// The field the path picks, or `nil` for the node's first offer.
    public var field: Field?

    /// Creates a path from its parts.
    public init(nodePath: String, field: Field? = nil) {
        self.nodePath = nodePath
        self.field = field
    }

    /// Reads `spelling`: a trailing `@` and a field name is the field, anything else is the
    /// node path whole.
    public init(_ spelling: String) {
        if let at = spelling.lastIndex(of: "@"),
           let field = Field(rawValue: String(spelling[spelling.index(after: at)...]))
        {
            self.init(nodePath: String(spelling[..<at]), field: field)
        } else {
            self.init(nodePath: spelling)
        }
    }
}
