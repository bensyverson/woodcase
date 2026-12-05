//
//  AddressNearMissTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A node path with a typo in it answers with the node it was probably meant to reach.
@MainActor
@Suite("Address near misses")
struct AddressNearMissTests {
    private func makeDocument() throws -> EditableDocument {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/addressing.pen")
        return try EditableDocument(from: PenParser.parse(contentsOf: url))
    }

    private func nearMisses(_ address: String, in doc: EditableDocument) -> [NodeAddressCandidate] {
        do {
            _ = try doc.resolve(address)
            Issue.record("\(address) resolved")
        } catch let EditingError.addressNotFound(_, nearMisses) {
            return nearMisses
        } catch {
            Issue.record("\(address) threw \(error)")
        }
        return []
    }

    private func message(_ address: String, in doc: EditableDocument) -> String {
        do {
            _ = try doc.resolve(address)
            return "resolved"
        } catch {
            return BatchErrorMessage.describe(error, in: doc, dialect: .command(file: "d.pen"))
        }
    }

    @Test("A mistyped last segment names the near child")
    func lastSegment() throws {
        let doc = try makeDocument()
        #expect(nearMisses("Dashboard/headr", in: doc) == [NodeAddressCandidate(id: "Hdr01", path: "Dashboard/Header")])
        #expect(nearMisses("Button/Labl", in: doc) == [NodeAddressCandidate(id: "Lbl01", path: "Button/Label")])
    }

    @Test("A mistyped middle segment names what the corrected path reaches")
    func middleSegment() throws {
        let doc = try makeDocument()
        #expect(nearMisses("Dashboard/Heder/Title", in: doc)
            == [NodeAddressCandidate(id: "Ttl01", path: "Dashboard/Header/Title")])
    }

    @Test("A mistyped first segment names the near node")
    func firstSegment() throws {
        let doc = try makeDocument()
        #expect(nearMisses("Dashbord/Header", in: doc).map(\.id) == ["Hdr01"])
        #expect(nearMisses("Dashbord", in: doc).map(\.id) == ["Dash1"])
    }

    @Test("A miss near nothing still lists no near misses")
    func nothingNear() throws {
        let doc = try makeDocument()
        #expect(nearMisses("Sidebar/Widget", in: doc).isEmpty)
    }

    @Test("A near miss leads with did you mean; an exact-name miss keeps its own sentence")
    func sentence() throws {
        let doc = try makeDocument()
        let near = message("Dashboard/headr", in: doc)
        #expect(near.contains("did you mean Dashboard/Header (Hdr01)?"), "\(near)")
        #expect(!near.contains("nodes with that name"), "\(near)")
        let exact = message("Dashboard/Footer/Title", in: doc)
        #expect(exact.contains("nodes with that name"), "\(exact)")
    }
}
