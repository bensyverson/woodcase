//
//  BatchErrorMessage+Locked.swift
//  Woodcase
//

import Foundation

/// The refusal of a write to a locked node, and the unlock that lifts it.
extension BatchErrorMessage {
    /// Describes a ``BatchError/nodeLocked(_:)`` refusal: what is locked, and the unlock to
    /// write first, in the reader's dialect.
    ///
    /// The unlock is always the remedy — there is no per-call way past a lock — and it is
    /// its own edit, so the activity log shows who lifted it.
    ///
    /// - Parameters:
    ///   - write: The refused write.
    ///   - dialect: Which grammar the unlock is written in.
    /// - Returns: The sentence.
    nonisolated static func locked(_ write: LockedWrite, dialect: RemedyDialect) -> String {
        let key = PenMetadata.WoodcaseKey.locked.propertyPath
        let statement = switch write.relation {
        case .isLocked:
            "\(write.path) is locked"
        case .insideLocked:
            "\(write.path) is inside \(write.lockedPath), which is locked"
        case .holdsLocked:
            "\(write.path) holds \(write.lockedPath), which is locked, and this edit would remove it"
        }
        let rule = "a locked node refuses every write to itself and everything inside it but its lock, visibility and name"
        let target = quotedJSON(write.lockedPath)
        let remedy = switch dialect {
        case .batch:
            #"unlock it first with `{"op":"set","target":\#(target),"props":{"\#(key)":false}}`"#
        case let .command(file):
            "unlock it first: run `woodcase set \(file) \(shellQuoted(write.lockedPath)) \(key)=false`"
        case .script:
            #"unlock it first with `doc.set(\#(target), { "\#(key)": false })`"#
        }
        return "\(statement), and \(rule) — \(remedy); the unlock is logged as its own edit"
    }

    /// A string as a JSON string literal, quotes and escapes included.
    private nonisolated static func quotedJSON(_ string: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? encoder.encode(string) else { return "\"\(string)\"" }
        return String(decoding: data, as: UTF8.self)
    }
}
