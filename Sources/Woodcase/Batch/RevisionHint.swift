//
//  RevisionHint.swift
//  Woodcase
//

import Foundation

/// What a write says when it accepted a document revision where a node's belongs.
///
/// A document revision that matches is strictly stronger than a node match, so the write
/// is right and goes ahead; but it is also suboptimal, because the document's revision
/// moves under any writer anywhere in the file. The house rule is *refuse when the result
/// would be wrong, hint when it is right but suboptimal*, and this is the hint: a value a
/// caller prints beside the answer, never a refusal.
public struct RevisionHint: Friendly {
    /// Which option carried the token.
    public enum Option: String, Friendly {
        /// `--rev`, or a batch line's `rev`.
        case rev
        /// A bare `--guard`, or a batch line's bare `guard`.
        case pin = "guard"
    }

    /// Creates a hint.
    ///
    /// - Parameters:
    ///   - option: Which option carried the token.
    ///   - token: The document revision that was quoted.
    public init(option: Option, token: String) {
        self.option = option
        self.token = token
    }

    /// Which option carried the token.
    public var option: Option

    /// The document revision that was quoted.
    public var token: String

    /// The hint as one sentence, naming the file so the commands it offers can be run.
    ///
    /// - Parameter file: The .pen file the write acted on, as the caller spelled it.
    /// - Returns: The sentence, without a prefix.
    public func message(file: String) -> String {
        """
        --\(option.rawValue) \(token) is the document's revision, not the node's. It matched, so the \
        write went ahead, but it will fail on any foreign write anywhere in the file. Quote the \
        node's `rev` instead: `woodcase get \(file) <node>` or `woodcase tree \(file) --json` prints it.
        """
    }
}
