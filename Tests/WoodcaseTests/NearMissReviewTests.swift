//
//  NearMissReviewTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The address and property near misses a review of the helper found plausible but
/// wrong (dMrRxM), or cut short without saying so (V3XXoY).
@MainActor
@Suite("Near misses: review findings")
struct NearMissReviewTests {
    /// A page of frames, each holding a child named `Ring 1`, beside `S1 Title`, which
    /// holds a text named `Title`.
    private func makeDocument(rings: Int) throws -> EditableDocument {
        let frames = (1 ... rings).map { index in
            """
            {"id": "Frm\(index)", "name": "Slide \(index)", "type": "frame", "width": 10, "height": 10,
             "children": [{"id": "Rng\(index)", "name": "Ring 1", "type": "frame", "width": 1, "height": 1}]}
            """
        }
        let json = """
        {"version": "2.26", "children": [
          {"id": "S1Tl0", "name": "S1 Title", "type": "frame", "width": 10, "height": 10,
           "children": [{"id": "Ttl01", "name": "Title", "type": "text", "content": "Hi"}]},
          {"id": "Oth01", "name": "Other", "type": "frame", "width": 10, "height": 10,
           "children": [{"id": "Ttl02", "name": "Title", "type": "text", "content": "Hi"}]},
          \(frames.joined(separator: ",\n"))
        ]}
        """
        return try EditableDocument(from: PenParser.parse(json))
    }

    private func failure(_ address: String, in doc: EditableDocument) -> (nearMisses: [NodeAddressCandidate], message: String) {
        do {
            _ = try doc.resolve(address)
            Issue.record("\(address) resolved")
            return ([], "")
        } catch {
            let message = BatchErrorMessage.describe(error, in: doc, dialect: .command(file: "d.pen"))
            if case let EditingError.addressNotFound(_, nearMisses) = error {
                return (nearMisses, message)
            }
            Issue.record("\(address) threw \(error)")
            return ([], message)
        }
    }

    // MARK: - dMrRxM

    @Test("A name one edit from a node is not padded with nodes two edits away")
    func addressBestTierOnly() throws {
        let doc = try makeDocument(rings: 1)
        let found = failure("S1Title", in: doc)
        #expect(found.nearMisses.map(\.id) == ["S1Tl0"], "\(found.message)")
    }

    @Test("A property near one another node type takes says so, rather than naming a farther path")
    func propertyOfAnotherType() throws {
        let doc = try makeDocument(rings: 1)
        let error = EditingError.unknownProperty(nodeID: "S1Tl0", key: "contnet", nodeType: "frame")
        let message = BatchErrorMessage.describe(error, in: doc, dialect: .command(file: "d.pen"))
        #expect(!message.contains("did you mean `common.context`"), "\(message)")
        #expect(message.contains("`kind.content`"), "\(message)")
        #expect(message.contains("a frame has no such property"), "\(message)")
    }

    // MARK: - V3XXoY

    @Test("Same-named near misses say the name is ambiguous, how many, and how to address one")
    func sameNamedCandidates() throws {
        let doc = try makeDocument(rings: 7)
        let found = failure("Ring1", in: doc)
        #expect(found.nearMisses.count == 7, "\(found.nearMisses)")
        #expect(found.message.contains("did you mean `Ring 1`?"), "\(found.message)")
        #expect(found.message.contains("7 nodes have that name"), "\(found.message)")
        #expect(found.message.contains("and 2 more"), "\(found.message)")
        #expect(found.message.contains("`#Rng1`"), "\(found.message)")
    }

    @Test("A short list of same-named near misses is listed whole, without a count of more")
    func fewSameNamedCandidates() throws {
        let doc = try makeDocument(rings: 2)
        let found = failure("Ring1", in: doc)
        #expect(found.message.contains("2 nodes have that name"), "\(found.message)")
        #expect(!found.message.contains("more"), "\(found.message)")
    }
}
