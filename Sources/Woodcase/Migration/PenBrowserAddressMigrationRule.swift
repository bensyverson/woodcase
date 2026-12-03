//
//  PenBrowserAddressMigrationRule.swift
//  Woodcase
//

import Foundation

/// Completes a bare `browser.url` in a document older than format 2.24, as Pen 0.3.22
/// does when it opens one.
///
/// An address with no scheme gains `http://` where its host, after any `user@`, is
/// `localhost`, a `*.localhost` name, four dot-separated numbers or a bracketed address,
/// and `https://` otherwise — a relative
/// file path included (`./local.html` becomes `https://./local.html`). An address that
/// already has a `scheme://`, an `about:`, `data:`, `mailto:` or `tel:` one, an absolute
/// path or a drive letter stays, and an empty address is removed.
///
/// Pen rewrites only the nodes of the tree, never an object that replaces a node in a
/// `ref`'s `descendants`, so neither does this rule.
public struct PenBrowserAddressMigrationRule: PenMigrationRule {
    /// Creates the rule.
    public init() {}

    /// Format 2.24, whose files keep a bare address.
    public let target = PenFormatVersion(major: 2, minor: 24)

    private enum Key {
        static let type = "type"
        static let children = "children"
        static let url = "url"
        static let browserType = "browser"
    }

    /// The schemes written without `//` that Pen leaves alone.
    private static let schemesWithoutSlashes = ["about:", "data:", "mailto:", "tel:", "file:"]

    /// The scheme added to an address on this machine or a literal address.
    private static let localScheme = "http://"

    /// The scheme added to any other bare address.
    private static let secureScheme = "https://"

    /// Whether a document's bytes could hold a browser.
    ///
    /// - Parameter data: The raw bytes of a .pen file.
    /// - Returns: `false` when the bytes never spell `browser`.
    public func mayApply(to data: Data) -> Bool {
        data.range(of: Data("\"\(Key.browserType)\"".utf8)) != nil
    }

    /// Rewrites every browser of the tree under the document's `children`.
    public func apply(toDocument document: inout [String: AnyCodable], diagnostics: PenDiagnosticCollector?) {
        guard case let .array(children)? = document[Key.children] else { return }
        document[Key.children] = .array(children.map { completing($0, diagnostics: diagnostics) })
    }

    private func completing(_ value: AnyCodable, diagnostics: PenDiagnosticCollector?) -> AnyCodable {
        guard case var .dictionary(node) = value else { return value }
        if node[Key.type] == .string(Key.browserType), case let .string(url)? = node[Key.url] {
            let completed = Self.completed(url)
            if completed != url {
                let id: String? = if case let .string(id)? = node["id"] {
                    id
                } else {
                    nil
                }
                diagnostics?.notice(
                    "A browser's address \"\(url)\" became \(completed.map { "\"\($0)\"" } ?? "unset") (format \(target)).",
                    stage: .migration, nodeID: id
                )
                node[Key.url] = completed.map(AnyCodable.string)
            }
        }
        if case let .array(children)? = node[Key.children] {
            node[Key.children] = .array(children.map { completing($0, diagnostics: diagnostics) })
        }
        return .dictionary(node)
    }

    /// An address as Pen writes it, or `nil` for an empty one, which it removes.
    static func completed(_ url: String) -> String? {
        guard !url.isEmpty else { return nil }
        let lowercased = url.lowercased()
        if url.hasPrefix("/")
            || url.prefixMatch(of: #/[A-Za-z][A-Za-z0-9+.\-]*:\/\//#) != nil
            || url.prefixMatch(of: #/[A-Za-z]:[\\\/]/#) != nil
            || schemesWithoutSlashes.contains(where: lowercased.hasPrefix)
        {
            return url
        }
        return (isLocal(lowercased) ? localScheme : secureScheme) + url
    }

    /// Whether a lowercased bare address names this machine or a literal address.
    private static func isLocal(_ address: String) -> Bool {
        var authority = address.prefix { !"/?#".contains($0) }
        // Pen takes everything through the first "@" as the user.
        if let at = authority.firstIndex(of: "@") {
            authority = authority[authority.index(after: at)...]
        }
        if authority.hasPrefix("[") {
            return true
        }
        let host = authority.prefix { $0 != ":" }
        return host == "localhost" || host.hasSuffix(".localhost")
            || host.wholeMatch(of: #/\d+\.\d+\.\d+\.\d+/#) != nil
    }
}
