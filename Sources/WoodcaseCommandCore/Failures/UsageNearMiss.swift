//
//  UsageNearMiss.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// What a mistyped verb, subcommand or enumerated option value is told instead of the
/// parser's own sentence.
///
/// ArgumentParser's answers are accurate and misleading in two places. A group with a
/// default subcommand (`vars`, `imports`, `pages`) reads an unknown word as the default's
/// *file* and reports "2 unexpected arguments" with the usage of `vars list`, though the
/// caller meant `vars rm`. And an enumerated option value that is a letter off lists every
/// accepted value without saying which one was meant.
///
/// Both lead here with the near candidate, chosen by the library's ``NearMiss``. The
/// parser's own message is kept after a value's suggestion, because its list of accepted
/// values is the part to check the suggestion against.
enum UsageNearMiss {
    /// Words an agent writes for a verb this tool spells differently.
    ///
    /// A near miss cannot find `rm` from `remove`; a rename is a spelling the edit
    /// distance does not reach. Each is used only when the group really has that verb.
    private static let synonyms: [String: String] = [
        "remove": "rm", "delete": "rm", "del": "rm", "ls": "list",
    ]

    /// Words for "show me what is here", which at the top level name no verb.
    private static let listingWords: Set<String> = ["ls", "list"]

    // MARK: - Subcommands

    /// The sentence for a command line whose verb or subcommand is a near miss.
    ///
    /// Walks the arguments down the verb tree. The first word that names no subcommand of
    /// the group it is in is the suspect; a word that looks like a path, a file that
    /// exists, or a word near nothing is the caller's operand and gets no suggestion.
    ///
    /// - Parameter arguments: The command line the parser refused, without the program
    ///   name.
    /// - Returns: One line for standard error naming the near verb and the repaired
    ///   command, or `nil` when the failure is not a mistyped verb.
    static func subcommandMessage(for arguments: [String]) -> String? {
        var group: any ParsableCommand.Type = WoodcaseCommand.self
        var owner = "woodcase"
        for (index, word) in arguments.enumerated() where !word.hasPrefix("-") {
            let subcommands = group.configuration.subcommands
            guard !subcommands.isEmpty else { return nil }
            let names = subcommands.map(commandName(of:))
            if let match = subcommands.first(where: { $0._commandName == word }) {
                group = match
                owner = match._commandName
                continue
            }
            guard isWord(word), let fix = replacement(for: word, among: names) else { return nil }
            var repaired = arguments
            repaired[index] = fix
            let kind = group == WoodcaseCommand.self ? "a woodcase verb" : "\(article(owner)) \(owner) subcommand"
            return "\(word) is not \(kind); did you mean `\(fix)`? "
                + "Run `woodcase \(repaired.map(shellWord).joined(separator: " "))`."
        }
        return nil
    }

    // MARK: - Values

    /// The sentence that leads the parser's message for a mistyped enumerated value.
    ///
    /// - Parameter parserMessage: ArgumentParser's text for the failure, which reads
    ///   `The value 'eror' is invalid for '--severity <severity>'. Please provide one of
    ///   'notice', 'warning' or 'error'.`
    /// - Returns: The near value and the option to run again with, or `nil` when the
    ///   text is another failure or no accepted value is near.
    static func valueMessage(in parserMessage: String) -> String? {
        guard let match = parserMessage.firstMatch(
            of: /The value '(?<typed>[^']*)' is invalid for '(?<target>[^' ]+)[^']*'\. Please provide one of (?<list>[^\n]*?)\.?(?:\n|$)/
        ) else { return nil }
        let typed = String(match.typed)
        let target = String(match.target)
        let accepted = match.list.matches(of: /'([^']+)'/).map { String($0.1) }
        guard let fix = NearMiss.nearest(to: typed, among: accepted, limit: 1).first else { return nil }
        let lead = "\(typed) is not a \(target) value; did you mean `\(fix)`?"
        guard target.hasPrefix("--") else { return lead }
        return "\(lead) Run again with `\(target) \(fix)`."
    }

    // MARK: - Private

    /// The group's verb a word was probably meant to be, by synonym and then by spelling
    /// — of a verb, or of a synonym for one.
    private static func replacement(for word: String, among names: [String]) -> String? {
        if let synonym = synonyms[word.lowercased()] {
            return names.contains(synonym) ? synonym : nil
        }
        // A listing word in a group with no list verb is not a typo: `ls` is one edit from
        // `js` and `list` from `lint`, and neither is what was meant.
        if listingWords.contains(word.lowercased()) {
            return nil
        }
        // A synonym is a spelling too, so `remov` reaches `rm` through `remove`.
        let spellings = names + synonyms.filter { names.contains($0.value) }.keys
        guard let near = NearMiss.nearest(to: word, among: spellings, limit: 1).first else { return nil }
        return names.contains(near) ? near : synonyms[near]
    }

    /// Whether a word could be a verb: not a path, an assignment, or a file that exists.
    private static func isWord(_ word: String) -> Bool {
        !word.contains(where: { "/.~=@".contains($0) }) && !FileManager.default.fileExists(atPath: word)
    }

    /// The word that selects a command. A function rather than a key path, which crashes
    /// the compiler on a static member.
    private static func commandName(of command: any ParsableCommand.Type) -> String {
        command._commandName
    }

    /// `a` or `an`, for the name of a group.
    private static func article(_ name: String) -> String {
        "aeiou".contains(name.first ?? "x") ? "an" : "a"
    }

    /// A word quoted for the shell only when it has to be.
    private static func shellWord(_ word: String) -> String {
        word.contains(where: { $0.isWhitespace || "'\"\\$`".contains($0) })
            ? "'\(word.replacingOccurrences(of: "'", with: "'\\''"))'" : word
    }
}
