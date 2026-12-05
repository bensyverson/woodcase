//
//  PenFileTransaction+Create.swift
//  Woodcase
//

import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

public extension PenFileTransaction {
    /// Creates a .pen file holding `document`, and records it as the file's first event.
    ///
    /// This is `woodcase new`'s write. The file never exists unlocked or half written:
    /// the encoded document goes to a temporary neighbor, the lock is taken on that, and
    /// the neighbor is then hard-linked into place — `link(2)` refuses an existing path,
    /// so creating is atomic and never overwrites. A transaction that opens the new path
    /// a moment later waits on the same lock until the ``ActivityEvent/Kind/new`` event
    /// is appended, so the file's history starts with its creation.
    ///
    /// ```swift
    /// let outcome = try await PenFileTransaction.create(
    ///     at: url, document: PenDocument(children: []), identity: "ana"
    /// )
    /// print(outcome.value)   // the new file's document revision
    /// ```
    ///
    /// - Parameters:
    ///   - url: Where to create the file: a bare `.pen`, whose directory must exist, or a
    ///     `.umbra` bundle, which is created — its parent must exist — holding
    ///     `document.pen`, with the `new` row in the bundle's own log.
    ///   - document: What the file holds.
    ///   - identity: The writer's name — the CLI's `--as` — or `nil` for the
    ///     unattributed writer.
    ///   - log: Where the event goes. `nil` resolves the file's own log.
    ///   - effect: ``WriteEffect/dryRun`` checks and encodes, then creates nothing and
    ///     records nothing.
    ///   - source: The bytes of the file `document` is made from, when it is: a convert,
    ///     an export or a Save As passes the original's. A connection Woodcase cannot
    ///     route keeps the line those bytes draw
    ///     (``PenConnectorRoutes/keepingLines(drawnIn:for:)``); with `nil`, as for a
    ///     document made from nothing, it is written with no line.
    /// - Returns: The new file's ``EditableDocument/documentRevision``, and how the
    ///   transaction ended.
    /// - Throws: ``PenFileError/cannotOpen(url:reason:)`` when something already exists
    ///   at `url`, ``PenFileError/writeFailed(url:reason:)`` when the file cannot be
    ///   written, and ``PenFormatWriteRefusal`` for a document this build may only
    ///   read.
    @discardableResult
    static func create(
        at url: URL,
        document: PenDocument,
        identity: String?,
        log: ActivityLog? = nil,
        effect: WriteEffect = .commit,
        keepingLinesDrawnIn source: Data? = nil
    ) async throws -> Outcome<String> {
        // A bundle is created through its document.pen; see PenLocation.
        let url = PenLocation(url).document
        let location = PenLocation(url)
        try document.requireWritableFormat(at: url)
        let revision = EditableDocument(from: document).documentRevision
        // Routed through the libraries beside the new file, as a later write of it will be.
        var routes = PenConnectorRoutes.settling(document, at: url)
        if let source {
            routes = routes.keepingLines(drawnIn: source, for: document)
        }
        let data = try encode(document, for: url, connectorRoutes: routes)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw PenFileError.cannotOpen(url: url, reason: alreadyExists)
        }
        guard effect == .commit else {
            return Outcome(value: revision, commit: .previewed, url: url)
        }

        if let bundle = location.bundle {
            try createBundleDirectory(bundle)
        }
        let temporary: URL
        do {
            temporary = try temporaryNeighbor(of: url)
            try data.write(to: temporary, options: .withoutOverwriting)
        } catch {
            throw PenFileError.writeFailed(url: url, reason: PenFileError.oneLineReason(error))
        }
        defer { unlink(temporary.path) }

        let lock = try await FileLock.acquire(temporary, mode: .exclusive, timeout: defaultTimeout)
        defer { lock.release() }
        guard link(temporary.path, url.path) == 0 else {
            let failure = errno
            throw failure == EEXIST
                ? PenFileError.cannotOpen(url: url, reason: alreadyExists)
                : PenFileError.writeFailed(url: url, reason: FileLock.systemMessage(failure))
        }

        let activity = log ?? ActivityLogLocation.log(for: url)
        try await activity.append([ActivityEvent(
            time: Date(), identity: identity ?? ActivityEvent.unattributed, file: url,
            op: .new, revision: revision, batch: UUID().uuidString
        )], as: identity ?? ActivityEvent.unattributed)
        return Outcome(value: revision, commit: .wrote, url: url)
    }

    /// Makes a bundle's directory, if it is not there yet. Its parent must exist, as a
    /// bare file's directory must: a create never makes more than the one document.
    private static func createBundleDirectory(_ bundle: URL) throws {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: bundle.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else {
                throw PenFileError.cannotOpen(url: bundle, reason: alreadyExists)
            }
            return
        }
        do {
            try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: false)
        } catch {
            throw PenFileError.writeFailed(url: bundle, reason: PenFileError.oneLineReason(error))
        }
    }

    /// Why a create was refused when its path was taken.
    private static let alreadyExists = "a file already exists there"
}
