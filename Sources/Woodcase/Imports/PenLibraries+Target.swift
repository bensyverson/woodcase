//
//  PenLibraries+Target.swift
//  Woodcase
//

import Foundation

/// Whether an import path a write is about to store points at a library that is there.
public extension PenLibraries {
    /// The file an import path names, when it is a file on disk that does not exist.
    ///
    /// The path is resolved exactly as ``load(importedBy:at:)`` resolves it, so "missing
    /// here" and "a `notFound` problem on the next read" are the same answer. A bundled
    /// or remote library is not a file this can check, and is never missing.
    ///
    /// - Parameters:
    ///   - path: The import path as the document would write it.
    ///   - document: The importing document's own file URL.
    /// - Returns: The resolved location, or `nil` when it exists or is not a local file.
    static func missingFile(at path: String, relativeTo document: URL) -> URL? {
        guard let url = location(of: path, relativeTo: document) else { return nil }
        let file = PenLocation(url).document
        let host = PenLocation(document.standardizedFileURL).document
        guard file != host, !FileManager.default.fileExists(atPath: file.path) else { return nil }
        return url
    }

    /// The import paths a missing one was probably meant to be: the same path with its
    /// last component replaced by a near name in the folder it points into.
    ///
    /// - Parameters:
    ///   - path: The import path as written.
    ///   - missing: Where it resolved to, from ``missingFile(at:relativeTo:)``.
    /// - Returns: The near paths, spelled the way `path` was — relative stays relative —
    ///   or none when the folder holds no near name or cannot be read.
    static func nearPaths(to path: String, missing: URL) -> [String] {
        let folder = missing.deletingLastPathComponent()
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let near = NearMiss.nearest(to: missing.lastPathComponent, among: entries)
        let stem = path.range(of: "/", options: .backwards).map { String(path[..<$0.upperBound]) } ?? ""
        return near.map { stem + $0 }
    }
}
