//
//  CRDTDocument+PageRecords.swift
//  Woodcase
//

import Foundation

/// A page's header as replica state.
///
/// The replica keeps the header values of every page id it has ever seen, with the
/// timestamp of each, whether or not the page is live. Creates and header writes take
/// them by plain last-writer-wins, and no delete drops or ignores one: a replica that
/// removed a page from its flat store still has the values to show it again, as the kept
/// page or after an undo, and every replica shows the same ones.
extension CRDTDocument {
    /// One page id's header values.
    public struct PageRecord: Friendly {
        /// The page's name; `nil` as a file left it out.
        public var name: LWWRegister<String?>

        /// Keys the file wrote on the page beyond its id, name and children.
        public var extras: LWWRegister<PenExtras>

        /// Creates a record with both fields written at one time.
        ///
        /// - Parameters:
        ///   - name: The name.
        ///   - extras: The unmodeled keys.
        ///   - timestamp: The writing operation's timestamp.
        public init(name: String?, extras: PenExtras, at timestamp: Timestamp) {
            self.name = LWWRegister(value: name, timestamp: timestamp)
            self.extras = LWWRegister(value: extras, timestamp: timestamp)
        }
    }

    /// Writes both header fields of a page's record, keeping the newer of each.
    ///
    /// - Parameters:
    ///   - pageID: The page.
    ///   - name: The name written.
    ///   - extras: The unmodeled keys written.
    ///   - timestamp: The writing operation's timestamp.
    func recordPageHeader(of pageID: String, name: String?, extras: PenExtras, at timestamp: Timestamp) {
        guard pageRecords[pageID] != nil else {
            pageRecords[pageID] = PageRecord(name: name, extras: extras, at: timestamp)
            return
        }
        pageRecords[pageID]?.name.set(name, at: timestamp)
        pageRecords[pageID]?.extras.set(extras, at: timestamp)
    }

    /// Writes one header field of a page's record. A record this write starts holds the
    /// other field as seeded: older than any write.
    ///
    /// - Parameters:
    ///   - write: The field and its value.
    ///   - pageID: The page.
    ///   - timestamp: The writing operation's timestamp.
    func recordPageProperty(_ write: CRDTOperation.PageHeaderWrite, of pageID: String, at timestamp: Timestamp) {
        if pageRecords[pageID] == nil {
            pageRecords[pageID] = PageRecord(name: nil, extras: PenExtras(), at: .seed)
        }
        switch write {
        case let .name(name): pageRecords[pageID]?.name.set(name, at: timestamp)
        case let .extras(extras): pageRecords[pageID]?.extras.set(extras, at: timestamp)
        }
    }
}
