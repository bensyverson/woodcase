//
//  Timestamp+Seed.swift
//  Woodcase
//

import Foundation

extension Timestamp {
    /// The time of state a replica was seeded with: older than any operation's.
    static let seed = Timestamp(time: 0, peerID: .genesis)
}
