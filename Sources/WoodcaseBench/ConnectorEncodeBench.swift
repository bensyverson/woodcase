//
//  ConnectorEncodeBench.swift
//  WoodcaseBench
//

import Foundation
import Woodcase

/// What writing a large document with connections costs: a file encode that lays the
/// document out to route its connections, against one handed the routes, and the asset
/// scan, which encodes the document only to find the files it points at.
///
/// Boards of text rows in vertical stacks, each board joined to the next by a top-level
/// connection; each line names the document's size.
enum ConnectorEncodeBench {
    /// The boards measured when none is given.
    private static let defaultBoards = 40

    /// The text rows in each board.
    private static let rowsPerBoard = 50

    /// The bench.
    static let bench = Bench(
        name: "connector-encode",
        summary: "File encodes of a large document with connections, routed here or handed routes, and the asset scan",
        arguments: "[boards]",
        run: { arguments in try run(arguments) }
    )

    /// `boards` boards in a row, each joined to the next.
    private static func json(boards: Int) -> String {
        var children: [String] = []
        for board in 0 ..< boards {
            let rows = (0 ..< rowsPerBoard).map { row in
                #"{"id":"T\#(board)_\#(row)","type":"text","content":"Row \#(row) of board \#(board)","fontSize":14}"#
            }
            children.append("""
            {"id":"B\(board)","type":"frame","x":\(board * 400),"y":0,"width":300,"layout":"vertical","gap":4,
             "children":[\(rows.joined(separator: ","))]}
            """)
        }
        for board in 0 ..< max(0, boards - 1) {
            children.append("""
            {"id":"C\(board)","type":"connection","stroke":"#18181B",
             "source":{"path":"B\(board)","anchor":"right"},"target":{"path":"B\(board + 1)","anchor":"left"}}
            """)
        }
        return #"{"version":"\#(PenDocument.currentFormatVersion)","children":[\#(children.joined(separator: ","))]}"#
    }

    /// Times each encode and the scan at the size asked for.
    private static func run(_ arguments: [String]) throws {
        guard let boards = arguments.first.map({ Int($0) }) ?? defaultBoards, boards >= 2 else {
            throw Bench.UsageError(description: "usage: WoodcaseBench connector-encode [boards]")
        }
        let document = try PenParser.parse(Data(json(boards: boards).utf8))
        let size = "boards \(boards) texts \(boards * rowsPerBoard) connections \(boards - 1)"
        let routes = PenConnectorRoutes.settling(document)
        try BenchClock.measure("connector-encode routes laid out here \(size)", runs: 5) {
            _ = try PenParser.encodeForFile(document)
        }
        try BenchClock.measure("connector-encode routes handed in \(size)", runs: 5) {
            _ = try PenParser.encodeForFile(document, connectorRoutes: routes)
        }
        BenchClock.measure("connector-encode settling alone \(size)", runs: 5) {
            _ = PenConnectorRoutes.settling(document)
        }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("connector-encode-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("doc.pen")
        try PenParser.encodeForFile(document, connectorRoutes: routes).write(to: url)
        try BenchClock.measure("connector-encode parse alone \(size)", runs: 5) {
            _ = try PenParser.parse(contentsOf: url)
        }
        try BenchClock.measure("connector-encode asset scan (parse included) \(size)", runs: 5) {
            _ = try PenBundle.localAssets(of: url)
        }
    }
}
