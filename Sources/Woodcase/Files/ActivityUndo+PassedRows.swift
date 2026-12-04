//
//  ActivityUndo+PassedRows.swift
//  Woodcase
//

import Foundation

extension ActivityUndo {
    /// The undos a walk has stepped over and the rows they reversed: what it takes to
    /// get from the document back to the state a ``ActivityEvent/Kind/merge`` row below
    /// them recorded.
    ///
    /// The log records no link from an undo to the row it reversed. An undo takes the
    /// newest row not yet reversed, so they pair as brackets do: each row stepped over
    /// as undone answers the latest undo still open, and the undos still open at a
    /// merge row reversed that many of the rows below it. Nothing rests on the pairing
    /// unless stepping back through the rows passed gives exactly the merge row's
    /// revision.
    struct PassedRows {
        /// The undos and reversed rows stepped over, newest first.
        private var rows: [ActivityEvent] = []

        /// The undos not yet paired with a row they reversed.
        private var open = 0

        /// How many rows below an unfolded merge row are still to be taken as reversed.
        private var reversedBelow = 0

        /// The undos met below an unfolded merge row not yet paired with a row they
        /// reversed: theirs come before any the open undos above it reversed.
        private var openBelow = 0

        /// Notes an undo, or a row an undo reversed, that the walk stepped over.
        ///
        /// - Parameter event: The row.
        mutating func pass(_ event: ActivityEvent) {
            rows.append(event)
            if event.op == .undo {
                open += 1
            } else {
                open = max(0, open - 1)
            }
        }

        /// The document stepped back through every row passed.
        ///
        /// - Parameter document: The document the walk began on.
        /// - Returns: A copy as it stood below those rows, or `nil` when no undo is
        ///   open or a row's inverse no longer applies.
        func rewinding(_ document: EditableDocument) -> EditableDocument? {
            guard open > 0 else { return nil }
            let rewound = EditableDocument(from: document.materialize())
            do {
                try rewound.replayingSettledState {
                    for operation in rows.flatMap(\.inverse) {
                        try rewound.apply(operation)
                    }
                }
            } catch {
                return nil
            }
            return rewound
        }

        /// Records that the merge row was reached from the rewound document, so the
        /// open undos' rows lie below it.
        mutating func reachBelow() {
            reversedBelow = open
            open = 0
            rows = []
        }

        /// Whether a row below an unfolded merge row is one an open undo reversed,
        /// counting it off if so.
        ///
        /// - Parameter event: The next row of the walk.
        /// - Returns: `true` when the row was reversed by an earlier call.
        mutating func takeReversed(_ event: ActivityEvent) -> Bool {
            guard reversedBelow > 0 else { return false }
            switch event.op {
            case .undo:
                openBelow += 1
                return false
            case .merge, .migrate, .new, .external:
                return false
            default:
                guard openBelow == 0 else {
                    openBelow -= 1
                    return false
                }
                reversedBelow -= 1
                return true
            }
        }
    }
}
