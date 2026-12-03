//
//  PenDocument+FormatVersion.swift
//  Woodcase
//

import Foundation

public extension PenDocument {
    /// The declared ``version``, parsed; `nil` when it is not a `major.minor` string.
    ///
    /// A document from ``PenParser`` always has one — the gate refuses anything else —
    /// so `nil` only happens to a document built by hand.
    var formatVersion: PenFormatVersion? {
        PenFormatVersion(version)
    }

    /// Where the declared version stands against the one Woodcase models, or `nil`
    /// when ``version`` does not parse.
    var formatRelation: PenFormatVersion.Relation? {
        formatVersion?.relation()
    }

    /// Why this build may only read the document, or `nil` when it may write it.
    ///
    /// An editor asks this to open a document view-only. The reason is the declared
    /// format version: a document of several pages may be written, though not by every
    /// writer (<doc:PenEngine>, *Pages*), so an app that shows one page keeps its own
    /// rule.
    ///
    /// - Parameter url: The file a write would replace, for the refusal; `nil` for bytes
    ///   with no file behind them.
    func writeRefusal(at url: URL? = nil) -> PenFormatWriteRefusal? {
        guard let declared = formatVersion, declared.relation().isReadOnly else { return nil }
        return PenFormatWriteRefusal(url: url, reason: .formatVersion(declared))
    }

    /// Refuses a write to a document of a format this build does not cover.
    ///
    /// Every writer calls this before it writes: ``PenFileTransaction`` before running
    /// a write body and again on what it is about to write, ``PenFileMigrator`` before
    /// rewriting bytes, ``PenParser/encodeForFile(_:)`` for anyone who writes the bytes
    /// themselves.
    ///
    /// - Parameter url: The file the write would replace, for the error; `nil` for
    ///   bytes with no file behind them.
    /// - Throws: ``PenFormatWriteRefusal`` for the reason ``writeRefusal(at:)`` gives.
    func requireWritableFormat(at url: URL?) throws {
        if let refusal = writeRefusal(at: url) {
            throw refusal
        }
    }
}

extension PenDocument {
    /// Refuses a document of several pages, for a writer that is not yet audited for
    /// them and could leave all but the first behind: a write transaction and the
    /// bundle writers.
    ///
    /// - Parameter url: The file the write would replace, for the error.
    /// - Throws: ``PenFormatWriteRefusal``.
    func requireSinglePage(at url: URL?) throws {
        guard pages.count > 1 else { return }
        throw PenFormatWriteRefusal(url: url, reason: .multiplePages(count: pages.count))
    }
}
