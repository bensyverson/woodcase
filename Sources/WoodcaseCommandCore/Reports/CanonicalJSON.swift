//
//  CanonicalJSON.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// JSON printed in the layout a `.pen` file is written in: sorted keys, two-space
/// indentation, `"key": value`.
///
/// A verb that prints a node, or a report wrapping one, prints it in that layout — so a
/// fragment can be handed to `-F` without a reformatting step. A fragment is printed as
/// Woodcase holds it, which differs from the file in one place: a dash stays in
/// `metadata.woodcase.strokeDash`, where a file write puts it in `strokeDash`. Reading
/// either spelling gives the same node. The bytes come from
/// ``Woodcase/PenParser/encodeCanonical(_:connectorRoutes:)``, the layout
/// ``Woodcase/PenFileTransaction`` writes in, so there is one canonical form and not
/// two. It checks no version: a read verb prints a file this build may only read.
///
/// ```swift
/// print(try CanonicalJSON.text(node))
/// ```
enum CanonicalJSON {
    /// Encodes a value as canonical `.pen` JSON text.
    ///
    /// - Parameter value: Anything `Encodable` — a node, a report, a document.
    /// - Returns: The JSON, with no trailing newline, so `print` supplies the only one.
    /// - Throws: Whatever `JSONEncoder` throws for a value that cannot be encoded.
    static func text(_ value: some Encodable) throws -> String {
        let data = try PenParser.encodeCanonical(value)
        var text = String(decoding: data, as: UTF8.self)
        if text.hasSuffix("\n") {
            text.removeLast()
        }
        return text
    }
}
