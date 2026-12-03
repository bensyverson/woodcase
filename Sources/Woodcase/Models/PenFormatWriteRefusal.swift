//
//  PenFormatWriteRefusal.swift
//  Woodcase
//

import Foundation

/// A write refused because it could lose part of a document: it declares a format
/// version the model does not cover — a newer minor, or another major
/// (``PenFormatVersion/Relation/isReadOnly``) — which no writer may write; or it has
/// more than one page, which some writers cannot write yet.
///
/// Reading such a file is a best effort through this build's model; writing it back would
/// silently drop or reshape part of it. So every writer refuses before anything is
/// written, and the file is left exactly as it was (<doc:PenEngine>, *The version gate*
/// and *Pages*).
///
/// The message says what and why; what to *do* depends on where the reader stands, so
/// the command line adds its own next step.
public struct PenFormatWriteRefusal: Error, Friendly, CustomStringConvertible {
    /// Why the document may only be read.
    public enum Reason: Friendly {
        /// It declares a format version this build may not write.
        case formatVersion(PenFormatVersion)
        /// It has more than one page, and the writer is not audited for pages.
        case multiplePages(count: Int)
    }

    /// Creates a refusal.
    ///
    /// - Parameters:
    ///   - url: The file the write would have replaced, or `nil` for bytes with no file.
    ///   - reason: Why the document may only be read.
    public init(url: URL?, reason: Reason) {
        self.url = url
        self.reason = reason
    }

    /// The file the write would have replaced, or `nil` for bytes with no file.
    public let url: URL?

    /// Why the document may only be read.
    public let reason: Reason

    /// One line naming the file, why, and the fact that it is read-only.
    public var description: String {
        "Cannot write \(url?.path ?? "the .pen input"): \(explanation), so it is read-only"
    }

    /// The reason as a clause.
    private var explanation: String {
        switch reason {
        case let .formatVersion(declared):
            "it declares .pen format \(declared), \(Self.difference(of: declared)) the "
                + "\(PenFormatVersion.current) this build models"
        case let .multiplePages(count):
            "it has \(count) pages, and this writer can write only a document of one page"
        }
    }

    /// How a declared version differs from the model's, ready to precede its number.
    private static func difference(of declared: PenFormatVersion) -> String {
        declared.relation() == .newerMinor ? "a newer minor version than" : "a different major version from"
    }
}
