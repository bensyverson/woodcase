//
//  InstanceReportFormatter.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// Renders an ``InstanceReport`` as the text `woodcase get --instances` prints.
///
/// The two header lines are exactly the ones a plain `woodcase get` prints for the same
/// node — name path then id, then `rev` and its revision — and the count follows, so a
/// reader who knows one verb reads the other. The instances follow under a header row
/// in the shape every row listing shares: the instance's own revision, its placement,
/// its address and its id last, cells under ``Woodcase/RowCell``'s rule, padded to the
/// widest cell, no line ending in a space. An instance a stored ref's overrides write is
/// placed `fill`, `replacement` or `repoint` rather than `stored`, so a reader knows a
/// write to it is an override on that ref, whose revision the row carries.
///
/// ```text
/// Chip  Cmp01
/// rev  3f2a19c0be47d581
/// docrev  9d41c7a05be8f326
/// 4 instances
/// rev               placement  path                    id
/// 6b1d0a94f2c37e58  stored     Board/Zeta              Zta01
/// 0c2e91d4a7b35f68  fill       Board/Holder/Body/Chip  Hld01/Chp01
/// 6b1d0a94f2c37e58  stored     Board/Alpha             Alp01
/// c07e5b3319aa8f42  stored     Second/Middle           Mid01
/// ```
enum InstanceReportFormatter {
    /// Renders the report as text.
    ///
    /// - Parameter report: The definition and its instances.
    /// - Returns: The whole of stdout, with no trailing newline. A definition nothing
    ///   points at is the header lines and `no instances` — never a blank answer a
    ///   reader could mistake for a failed read.
    static func text(_ report: InstanceReport) -> String {
        let definition = report.definition
        let header = "\(RowCell.text(definition.address))  \(definition.id)\nrev  \(definition.rev)\ndocrev  \(report.documentRevision)\n\(count(report))"
        guard !report.instances.isEmpty else { return header }

        let rows = report.instances.map { instance in
            [instance.rev, instance.placement.rawValue, RowCell.text(instance.address), RowCell.text(instance.id)]
        }
        return header + "\n" + AlignedTable.text([["rev", "placement", "path", "id"]] + rows)
    }

    /// Renders the report as the `--json` object.
    ///
    /// - Parameter report: The definition and its instances.
    /// - Returns: The canonical JSON text.
    /// - Throws: Whatever the JSON encoder throws.
    static func json(_ report: InstanceReport) throws -> String {
        try CanonicalJSON.text(report)
    }

    /// `no instances`, `1 instance` or `N instances`.
    private static func count(_ report: InstanceReport) -> String {
        switch report.instances.count {
        case 0: "no instances"
        case 1: "1 instance"
        case let many: "\(many) instances"
        }
    }
}
