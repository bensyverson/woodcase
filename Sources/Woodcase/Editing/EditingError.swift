//
//  EditingError.swift
//  Woodcase
//

import Foundation

/// Errors thrown by ``EditableDocument`` when an editing operation fails validation.
///
/// Each case identifies a specific constraint violation, carrying the relevant
/// identifiers so callers can present precise diagnostics.
public enum EditingError: Error, Equatable, Sendable {
    /// The node with the given ID does not exist in the document.
    case nodeNotFound(id: String)

    /// A node with this ID already exists in the document, or twice in one subtree.
    case duplicateNodeID(id: String)

    /// No page with this id exists in the document.
    case pageNotFound(id: String)

    /// The page is the document's only one, which cannot be deleted.
    case lastPage(id: String)

    /// An insert or a move named a page and a parent: a node under a parent is on its
    /// parent's page.
    case pageWithParent(pageID: String, parentID: String)

    /// A page's unmodeled keys hold one of the page's own — `type`, `id`, `name` or
    /// `children` — which writing the page would overwrite.
    case reservedPageExtras(pageID: String, key: String)

    /// A write of a variants set's axes, a variant's values or a `ref`'s `variant` that
    /// Pen would read otherwise.
    case variantWriteRefused(nodeID: String, reason: VariantWriteRefusal)

    /// A write making a note or a browser reusable, which Pen drops on save.
    case reusableNotKept(nodeID: String, type: String)

    /// A write of the retired `metadata.woodcase.tint`; a note's color is `kind.color`.
    case noteTintRetired(nodeID: String)

    /// A supplied node id is not one the .pen format allows.
    ///
    /// See ``PenID/isValid(_:)`` for the rule: a non-empty string with no `/` in it.
    /// A collaborative document also refuses ``CRDTDocument/rootListID``, as the id of a
    /// node or a page.
    case invalidNodeID(id: String)

    /// The specified parent node does not exist in the document.
    case parentNotFound(id: String)

    /// The target parent node cannot have children (not a frame or group).
    case cannotHaveChildren(parentID: String)

    /// The insertion index is out of bounds for the target children array.
    case invalidIndex(index: Int, count: Int)

    /// Moving the node to the target parent would create a cycle in the tree.
    case wouldCreateCycle(nodeID: String, targetParentID: String)

    /// In a collaborative document, the replicated tree holds the target parent inside
    /// the node, through a container a collaborator deleted: the loop cannot be seen in
    /// the document, and every peer would refuse the move.
    case wouldCreateReplicatedCycle(nodeID: String, targetParentID: String)

    /// No variable with this name exists in the document.
    case variableNotFound(name: String)

    /// A variable with this name already exists in the document.
    case variableAlreadyExists(name: String)

    /// No import with this alias exists in the document.
    case importNotFound(alias: String)

    /// An import with this alias already exists in the document.
    case importAlreadyExists(alias: String)

    /// No theme axis with this name exists in the document.
    case themeAxisNotFound(name: String)

    /// A theme axis with this name already exists in the document.
    case themeAxisAlreadyExists(name: String)

    /// The specified node is not a `ref` node.
    case notARefNode(id: String)

    // MARK: - Property patches

    /// A property path is not a property of this node.
    ///
    /// `key` is the path as written (`"kind.fontSize"`); `nodeType` is the node's
    /// type name (`"rectangle"`) so a message can say why the key does not apply.
    case unknownProperty(nodeID: String, key: String, nodeType: String)

    /// A property path is known but the supplied value has the wrong shape.
    ///
    /// `expected` and `actual` are short human descriptions (`"number or $variable"`,
    /// `"string"`), used verbatim in the message.
    case propertyTypeMismatch(nodeID: String, key: String, expected: String, actual: String)

    /// A key is not a property of the document root.
    ///
    /// The vocabulary is ``DocumentPropertyCodec``'s: `fonts`, `version`, `fileToken`,
    /// `variables`, `imports` and `themes` (each table's declaration), and
    /// `extras.<key>` for a root key the model does not claim. `key` is the key as
    /// written.
    case unknownDocumentProperty(key: String)

    /// A document property key is known but the supplied value has the wrong shape.
    ///
    /// `expected` and `actual` are the same short descriptions
    /// ``propertyTypeMismatch(nodeID:key:expected:actual:)`` carries.
    case documentPropertyTypeMismatch(key: String, expected: String, actual: String)

    /// A write to a node's `metadata.woodcase` gives a key a value its shape refuses.
    ///
    /// Only an agent's write is held to the shapes (``PenMetadata/WoodcaseKey/shape``,
    /// the post-it convention among them), and only on a key it changes, so a file that
    /// already holds a misspelling still opens and a write that leaves that key alone
    /// still passes. `key` is the path (`common.metadata.woodcase.state`), `value` the
    /// rejected value as JSON, `accepted` the spellings the key takes
    /// (``PenMetadata/WoodcaseKey/spellings``, or `["a string"]` / `["a number"]` for a
    /// free key), and `suggestion` the closest of them, when one is close.
    case postItMetadataRejected(nodeID: String, key: String, value: String, accepted: [String], suggestion: String?)

    /// A write to a text node's `metadata.woodcase.spans` gives it a value that is not
    /// spans Woodcase can draw (``PenTextSpans/init(metadataValue:)``): `reason` says what
    /// is wrong, such as `run 2 has an unknown key "bold"`. Held to the same rule as
    /// ``postItMetadataRejected(nodeID:key:value:accepted:suggestion:)``: only an authored
    /// write that changes the key.
    case textSpansRejected(nodeID: String, reason: String)

    /// A write names a Woodcase-owned key at the path it is stored under, which only the
    /// codec writes: `path` is the storage path as written
    /// (`common.metadata.woodcase.strokeDash`), `naturalPath` the path to write instead
    /// (`kind.strokeDash`; ``PenMetadata/WoodcaseKey/naturalPath``).
    case storedAtNaturalPath(nodeID: String, path: String, naturalPath: String)

    // MARK: - Addressing

    /// An address matched more than one node. Every candidate is listed with its
    /// full name path so the caller can pick one by id.
    case ambiguousAddress(address: String, candidates: [NodeAddressCandidate])

    /// An address matched no node. `nearMisses` lists, each with its full name path,
    /// the nodes a mistyped segment was near (see ``NearMiss``), or failing that the
    /// nodes whose name matches the address's last segment.
    case addressNotFound(address: String, nearMisses: [NodeAddressCandidate])

    /// An address named a page where a node is wanted.
    case pageNotNode(address: String, pageID: String)

    /// No page answers to a page argument. `pages` lists every page, by id and name.
    case pageNotNamed(address: String, pages: [NodeAddressCandidate])

    /// A page argument matches more than one page: names may repeat. Every candidate is
    /// listed by id and name.
    case ambiguousPage(address: String, candidates: [NodeAddressCandidate])

    // MARK: - Consequence guards

    /// Deleting this reusable component would silently turn its instances into
    /// plain frames. Refused unless the caller asks to detach them first.
    case componentHasInstances(componentID: String, instanceIDs: [String])

    /// Replacing this reusable component with a subtree of a different type would
    /// change what every instance of it draws, and would not converge between peers.
    /// Refused: rebuild the definition's contents, or change its type only once
    /// nothing points at it.
    case componentTypeChange(componentID: String, from: String, to: String, instanceIDs: [String])

    /// An override was addressed to a descendant that does not exist in the
    /// instance's component. `candidates` lists what the component does contain,
    /// each as an id-path plus full name path, so the caller can pick one.
    case overrideTargetNotFound(refID: String, descendantKey: String, candidates: [NodeAddressCandidate])

    /// A raw ``EditOperation/OverrideDescendant`` would store a key naming a node the
    /// instance wrote into a slot itself.
    ///
    /// The node is the instance's own slot content: Pen does not let the instance's
    /// keys reach it, drops such a key from the file and draws the node as written, and
    /// the expansion does the same. The node is edited where it is written — the
    /// `children` of the slot at `slotPath` — which is what an `override` *addressed* to
    /// it does (``BatchApplier`` plans it through `EditableDocument.slotFillRewrite(of:)`),
    /// so only a caller building the raw operation itself meets this.
    case overrideOnOwnSlotContent(refID: String, descendantKey: String, slotPath: String)

    /// An override's value is not one the node it patches can take.
    ///
    /// An override is merged onto the component's node as raw JSON when the instance
    /// expands, and a value of the wrong shape makes that merge fail — leaving the
    /// unpatched node, an override that reads back forever and never draws. Refused
    /// instead, at the write, where the caller can still correct it.
    ///
    /// `key` is the raw .pen key as it will be stored; `expected` and `actual` are the
    /// same short descriptions
    /// ``propertyTypeMismatch(nodeID:key:expected:actual:)`` carries.
    case overrideValueRejected(
        refID: String,
        descendantKey: String,
        key: String,
        expected: String,
        actual: String
    )

    /// A root override named a key the `ref` node reserves for itself.
    ///
    /// Root overrides are the ref node's own non-reserved top-level keys, so a reserved
    /// one would come back meaning the instance rather than the component root it was
    /// aimed at. `reason` says which family reserved it, and so which command writes it.
    case rootOverrideKeyReserved(refID: String, key: String, reason: RootOverrideRefusal)

    /// A root override's value is not one the component's root node can take.
    ///
    /// The root's half of ``overrideValueRejected(refID:descendantKey:key:expected:actual:)``,
    /// refused for the same reason: the patcher's answer to a merge that will not decode
    /// is the unpatched node, so the override would read back forever and never draw.
    case rootOverrideValueRejected(refID: String, key: String, expected: String, actual: String)

    // MARK: - Revisions

    /// A node's current revision differs from the one the caller expected.
    case revisionConflict(nodeID: String, expected: String, actual: String)

    // MARK: - Component loops

    /// The edit would make components contain each other — a component that renders an
    /// instance of itself, directly or through others — which is a design error
    /// (``ComponentLoop``).
    ///
    /// `path` is the loop the edit would close, as component ids in render order and
    /// closed: the component the edit writes into, the one it would render, each one
    /// after that, and the first again — `["Card", "Badge", "Card"]`, or
    /// `["Row", "Row"]` for a component that would render itself.
    case wouldCloseComponentLoop(path: [String])
}
