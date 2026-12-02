//
//  PenFormatWriteRefusal.swift
//  Woodcase
//

import Foundation

/// A write refused because the document declares a format version this build may
/// read but not write — a newer minor, or another major version
/// (``PenFormatVersion/Relation/isReadOnly``).
///
/// Reading such a file is a best effort through this build's model; writing it back would
/// lay that model over a schema this build does not know, silently dropping or
/// reshaping whatever changed. So every writer refuses before anything is written, and
/// the file is left exactly as it was (<doc:PenEngine>, *The version gate*).
///
/// The message says what and why; what to *do* depends on where the reader stands, so
/// the command line adds its own next step.
public struct PenFormatWriteRefusal: Error, Friendly, CustomStringConvertible {
    /// Creates a refusal.
    ///
    /// - Parameters:
    ///   - url: The file the write would have replaced, or `nil` for bytes with no file.
    ///   - declared: The version the document declares.
    public init(url: URL?, declared: PenFormatVersion) {
        self.url = url
        self.declared = declared
    }

    /// The file the write would have replaced, or `nil` for bytes with no file.
    public let url: URL?

    /// The version the document declares.
    public let declared: PenFormatVersion

    /// One line naming the file, the two versions and the fact that it is read-only.
    public var description: String {
        "Cannot write \(url?.path ?? "the .pen input"): it declares .pen format \(declared), "
            + "\(difference) the \(PenFormatVersion.current) this build models, "
            + "so it is read-only"
    }

    /// How the declared version differs from the model's, ready to precede its number.
    private var difference: String {
        declared.relation() == .newerMinor ? "a newer minor version than" : "a different major version from"
    }
}
