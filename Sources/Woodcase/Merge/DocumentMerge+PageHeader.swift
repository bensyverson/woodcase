//
//  DocumentMerge+PageHeader.swift
//  Woodcase
//

import Foundation

/// The three-way merge of a one-page document's header: its page's id, name and extras,
/// taken as one value. Documents of several pages are not merged yet.
extension DocumentMerge {
    /// What the merge of the headers came to.
    struct PageHeaderMerge: Friendly {
        /// Operations to apply before the node merge's.
        var operations: [EditOperation] = []

        /// The conflict, when both sides changed the header differently.
        var conflict: MergeConflict?

        /// Whether the merged header differs from theirs.
        var keepsLocalChanges = false
    }

    /// Merges the headers: theirs when ours equals the base's, else ours, with a
    /// conflict when both changed it differently.
    ///
    /// A new page id is taken by inserting the page under it, moving every board over
    /// and deleting the old one.
    ///
    /// - Parameters:
    ///   - base: The base, of one page.
    ///   - ours: The local document, of one page.
    ///   - theirs: The external version, of one page.
    /// - Returns: The merge, or `nil` when the new id cannot be taken because a node
    ///   holds it on one side.
    static func mergePageHeader(
        base: EditableDocument, ours: EditableDocument, theirs: EditableDocument
    ) -> PageHeaderMerge? {
        let (before, local, external) = (base.pages[0].header, ours.pages[0].header, theirs.pages[0].header)
        guard local != external else { return PageHeaderMerge() }
        guard external != before else { return PageHeaderMerge(keepsLocalChanges: true) }
        guard local == before else {
            let conflict = MergeConflict(
                subject: .pageHeader(pageID: local.id), kind: .bothChanged,
                base: value(of: before), ours: value(of: local), theirs: value(of: external)
            )
            return PageHeaderMerge(conflict: conflict, keepsLocalChanges: true)
        }
        guard local.id != external.id else {
            return PageHeaderMerge(operations: [.updatePage(EditOperation.UpdatePage(
                pageID: local.id, name: external.name, extras: external.extras
            ))])
        }
        guard ours.nodes[external.id] == nil, theirs.nodes[local.id] == nil else { return nil }
        var operations: [EditOperation] = [.insertPage(EditOperation.InsertPage(page: external, index: 1))]
        operations += ours.firstPageRootIDs.map {
            .moveNode(EditOperation.MoveNode(nodeID: $0, newParentID: nil, pageID: external.id))
        }
        operations.append(.deletePage(EditOperation.DeletePage(pageID: local.id)))
        return PageHeaderMerge(operations: operations)
    }

    /// A header as a conflict carries it.
    private static func value(of page: PenPage) -> AnyCodable {
        var fields = page.extras.values
        fields["id"] = .string(page.id)
        fields["name"] = page.name.map(AnyCodable.string) ?? .null
        return .dictionary(fields)
    }
}
