//
//  EditableDocument+WritePolicy.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Runs `body` as a replay toward a settled state (``WritePolicy/settled``), then
    /// puts the policy back as it was.
    ///
    /// For a session's undo, redo and rollback, which return to states the document held,
    /// and for a file merge's operations, which take what the file's writer holds.
    ///
    /// - Parameter body: The operations to replay.
    /// - Returns: Whatever `body` returns.
    /// - Throws: Whatever `body` throws.
    func replayingSettledState<T>(_ body: () throws -> T) rethrows -> T {
        let previous = _writePolicy
        _writePolicy = .settled
        defer { _writePolicy = previous }
        return try body()
    }
}
