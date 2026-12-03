import Foundation
import Woodcase

/// Computes output filenames and paths for rendered files.
enum OutputNamer {
    /// Computes the output filename for a rendered frame.
    ///
    /// - Parameters:
    ///   - baseName: The .pen filename without extension.
    ///   - frameName: The frame's name (nil for single-frame documents).
    ///   - format: Output format (png or pdf).
    ///   - scale: Render scale factor.
    ///   - isMultiFrame: Whether the document contains multiple frames.
    /// - Returns: A filename like `myfile-Screen1@2x.png`.
    static func filename(
        baseName: String,
        frameName: String?,
        format: OutputFormat,
        scale: Int,
        isMultiFrame: Bool,
        activeThemeValues: [String] = []
    ) -> String {
        // PDF: one file per theme combination (frames are pages)
        if format == .pdf {
            return "\(baseName).pdf"
        }

        var name = baseName
        if isMultiFrame, let frameName {
            var cleaned = frameName
            if !activeThemeValues.isEmpty {
                cleaned = stripThemeSuffixes(cleaned, values: activeThemeValues)
            }
            name += "-\(sanitize(cleaned))"
        }
        if scale > 1 {
            name += "@\(scale)x"
        }
        name += ".png"
        return name
    }

    /// A board of a document of several pages, to be named.
    struct PagedBoard: Friendly {
        /// Its page's name, or the page's id when it has none.
        let page: String
        /// Its name, or `nil`.
        let name: String?
        /// Its id.
        let id: String
    }

    /// The PNG filenames of the boards written into one directory from a document of
    /// several pages: `base-page-board@2x.png`, a board without a name under its id.
    ///
    /// Page and board names may repeat, so a name more than one board claims takes each
    /// claimant's id (`base-page-board-id@2x.png`), and one still taken is numbered
    /// (`-2`, `-3`). Names are compared without case, as the default macOS volume
    /// compares them.
    ///
    /// - Parameters:
    ///   - baseName: The .pen filename without extension.
    ///   - boards: The boards, in the order they are written.
    ///   - scale: Render scale factor.
    ///   - activeThemeValues: The theme options to strip from board names.
    /// - Returns: One filename per board, in order, no two alike.
    static func pagedFilenames(
        baseName: String, boards: [PagedBoard], scale: Int, activeThemeValues: [String] = []
    ) -> [String] {
        let stems = boards.map { board in
            let name = board.name.map { stripThemeSuffixes($0, values: activeThemeValues) } ?? board.id
            return "\(baseName)-\(sanitize(board.page))-\(sanitize(name.isEmpty ? board.id : name))"
        }
        let claims = Dictionary(stems.map { (caseFolded($0), 1) }, uniquingKeysWith: +)
        // The names one board alone claims are given out first, so no other board's
        // suffixed name can take one.
        var taken = Set(stems.map(caseFolded).filter { claims[$0] == 1 })
        return zip(boards, stems).map { board, stem in
            var chosen = stem
            if claims[caseFolded(stem)] != 1 {
                let identified = "\(stem)-\(sanitize(board.id))"
                chosen = identified
                var number = 1
                while taken.contains(caseFolded(chosen)) {
                    number += 1
                    chosen = "\(identified)-\(number)"
                }
                taken.insert(caseFolded(chosen))
            }
            return scale > 1 ? "\(chosen)@\(scale)x.png" : "\(chosen).png"
        }
    }

    /// A name as a case-insensitive volume compares it: full case folding, which takes
    /// `straße` and `STRASSE` for one name where lowercasing does not.
    private static func caseFolded(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: nil)
    }

    /// Removes parenthesized substrings that match any of the given theme values.
    private static func stripThemeSuffixes(
        _ name: String, values: [String]
    ) -> String {
        var result = name
        for value in values {
            let pattern = "\\s*\\(\(NSRegularExpression.escapedPattern(for: value))\\)"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: ""
                )
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func sanitize(_ value: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:*?\"<>| ")
        return value.unicodeScalars
            .map { unsafe.contains($0) ? "-" : String($0) }
            .joined()
    }
}
