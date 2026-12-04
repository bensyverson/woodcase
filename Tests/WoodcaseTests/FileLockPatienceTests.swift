//
//  FileLockPatienceTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The rule that decides when a lock waiter gives up: a quiet file for the whole timeout,
/// not merely a long wait.
struct FileLockPatienceTests {
    private let start = ContinuousClock.now
    private let timeout: Duration = .seconds(5)

    /// Holds the mutable patience so a look can sit inside `#expect`.
    private final class Watcher {
        init(_ patience: FileLock.Patience, start: ContinuousClock.Instant) {
            self.patience = patience
            self.start = start
        }

        private var patience: FileLock.Patience
        private let start: ContinuousClock.Instant

        func look(_ second: Int, _ identity: FileLock.Identity?) -> Bool {
            patience.isExhausted(at: start.advanced(by: .seconds(second)), seeing: identity)
        }
    }

    private func identity(_ inode: UInt64) -> FileLock.Identity {
        FileLock.Identity(device: 1, inode: inode, seconds: 10, nanoseconds: 0)
    }

    @Test("A file nobody touches runs out the timeout, however often it is looked at")
    func quietFileExpires() {
        let patience = Watcher(FileLock.Patience(timeout: timeout, now: start), start: start)
        for second in 0 ..< 5 {
            #expect(!patience.look(second, identity(1)))
        }
        #expect(patience.look(5, identity(1)))
    }

    @Test("A commit that replaces the file restarts the clock: the holders are making progress")
    func commitRestartsTheClock() {
        let patience = Watcher(FileLock.Patience(timeout: timeout, now: start), start: start)
        #expect(!patience.look(4, identity(1)))
        // Another saver committed at ~4s, so the file is alive; 8s is 4s after that.
        #expect(!patience.look(4, identity(2)))
        #expect(!patience.look(8, identity(2)))
        #expect(patience.look(9, identity(2)))
    }

    @Test("An in-place write restarts the clock too")
    func modificationRestartsTheClock() {
        let patience = Watcher(FileLock.Patience(timeout: timeout, now: start), start: start)
        _ = patience.look(4, identity(1))
        let touched = FileLock.Identity(device: 1, inode: 1, seconds: 11, nanoseconds: 0)
        #expect(!patience.look(8, touched))
    }

    @Test("A commit that lands before the first look counts when the baseline was read first")
    func baselineBeforeFirstAttempt() {
        let patience = Watcher(
            FileLock.Patience(timeout: timeout, now: start, seeing: identity(1)), start: start
        )
        // The commit happened between the baseline and the first failed attempt (~4s).
        #expect(!patience.look(4, identity(2)))
        #expect(!patience.look(8, identity(2)))
        #expect(patience.look(9, identity(2)))
    }

    @Test("A path that cannot be examined counts as no progress")
    func unreadablePathIsNotProgress() {
        let patience = Watcher(FileLock.Patience(timeout: timeout, now: start), start: start)
        #expect(patience.look(5, nil))
    }

    @Test("A file that keeps changing under a holder that never lets go still runs out at the ceiling")
    func ceilingBoundsTheWait() {
        let patience = Watcher(FileLock.Patience(timeout: timeout, now: start), start: start)
        var gaveUp: Int?
        for second in 0 ..< 600 where patience.look(second, identity(UInt64(second))) {
            gaveUp = second
            break
        }
        #expect(gaveUp != nil, "an ever-changing file must not be waited on forever")
        #expect((gaveUp ?? 0) >= 5)
    }
}
