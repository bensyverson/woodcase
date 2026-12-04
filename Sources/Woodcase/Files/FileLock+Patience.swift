//
//  FileLock+Patience.swift
//  Woodcase
//

import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

extension FileLock {
    /// What a waiter can see of the file from outside the lock: which file lives at the
    /// path and when it was last written.
    ///
    /// A holder that commits changes it (a transaction renames a new file into place; an
    /// in-place write moves the modification time), so a change between two looks means
    /// someone got the lock, finished and let go.
    struct Identity: Hashable {
        /// The device the file is on.
        let device: UInt64
        /// The file's inode.
        let inode: UInt64
        /// Whole seconds of the modification time.
        let seconds: Int
        /// The nanosecond part of the modification time.
        let nanoseconds: Int

        /// Looks at the file now.
        ///
        /// - Parameter path: The locked file's path.
        /// - Returns: Its identity, or `nil` when it cannot be examined.
        static func of(path: String) -> Identity? {
            var status = stat()
            guard stat(path, &status) == 0 else { return nil }
            #if canImport(Darwin)
                let modified = status.st_mtimespec
            #else
                let modified = status.st_mtim
            #endif
            return Identity(
                device: UInt64(truncatingIfNeeded: status.st_dev),
                inode: UInt64(truncatingIfNeeded: status.st_ino),
                seconds: Int(modified.tv_sec),
                nanoseconds: Int(modified.tv_nsec)
            )
        }
    }

    /// When a lock waiter gives up.
    ///
    /// A fixed deadline conflates two situations: a holder that is stuck, and a waiter
    /// that is starved. Polling with `LOCK_NB` has no queue, so on a saturated machine a
    /// waiter can lose every race for longer than the timeout while the holders ahead of
    /// it finish one after another. The wait is therefore measured in *quiet* time: each
    /// time the file's ``Identity`` changes the clock restarts, and a file nobody
    /// commits to (a holder that never lets go) still runs out `timeout` after its last
    /// sign of life.
    ///
    /// Restarts are not unlimited: a holder that never lets go while something else keeps
    /// rewriting the file (a stuck writer in a loop, a sync service touching the
    /// modification time) would otherwise be waited on forever, so the wait also ends
    /// ``ceilingFactor`` timeouts after it began, whatever the file does.
    struct Patience {
        /// Starts waiting.
        ///
        /// - Parameters:
        ///   - timeout: How long the file may stay quiet before the waiter gives up.
        ///   - now: When the wait began.
        ///   - baseline: The file as seen before the first attempt, so a commit that lands
        ///     before the first failed attempt still counts as progress.
        init(timeout: Duration, now: ContinuousClock.Instant, seeing baseline: Identity? = nil) {
            self.timeout = timeout
            deadline = now.advanced(by: timeout)
            ceiling = now.advanced(by: timeout * Self.ceilingFactor)
            lastSeen = baseline
        }

        /// How many timeouts the whole wait may last, however often the file changes.
        static let ceilingFactor = 12

        private let ceiling: ContinuousClock.Instant

        /// How long the file may stay quiet.
        let timeout: Duration

        private var deadline: ContinuousClock.Instant
        private var lastSeen: Identity?

        /// Records a look at the file and says whether to stop waiting.
        ///
        /// - Parameters:
        ///   - now: The time of the look.
        ///   - identity: The file as seen now, or `nil` when it could not be examined.
        /// - Returns: `true` once the file has been quiet for the whole timeout.
        mutating func isExhausted(at now: ContinuousClock.Instant, seeing identity: Identity?) -> Bool {
            if let identity, let lastSeen, identity != lastSeen {
                deadline = now.advanced(by: timeout)
            }
            if let identity {
                lastSeen = identity
            }
            return now >= min(deadline, ceiling)
        }
    }
}
