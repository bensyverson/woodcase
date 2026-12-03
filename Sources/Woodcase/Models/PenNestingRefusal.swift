//
//  PenNestingRefusal.swift
//  Woodcase
//

import Foundation

/// A document too deeply nested to be written as a file.
///
/// Foundation's JSON writer stops at about 512 nested objects and arrays, and a page
/// (format 2.26) adds two levels around the tree: a file older than 2.26 near the
/// reader's limit still reads, and cannot be written in the new shape. The writer's own
/// error holds the whole tree, which overflows a small stack when printed, so this
/// replaces it.
public struct PenNestingRefusal: Error, Friendly, CustomStringConvertible {
    /// Creates a refusal.
    public init() {}

    public var description: String {
        "Cannot write this document: it is nested too deeply for a JSON file, which holds about "
            + "253 frames inside one another. Remove a level of nesting."
    }

    /// Whether an encoding failure is the JSON writer's nesting limit.
    ///
    /// - Parameter error: What `JSONEncoder` threw.
    static func explains(_ error: EncodingError) -> Bool {
        guard case let .invalidValue(_, context) = error,
              let underlying = context.underlyingError as NSError?
        else { return false }
        // The writer reports its limit as unreadable data; a value it cannot spell, such
        // as an infinite number, carries no underlying error.
        return underlying.domain == NSCocoaErrorDomain
            && underlying.code == CocoaError.Code.propertyListReadCorrupt.rawValue
    }
}
