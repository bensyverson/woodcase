//
//  FigmaImport.swift
//  Woodcase
//

/// A Figma selection as Pen: the clip a paste takes, and every loss on the way.
public struct FigmaImport: Friendly {
    /// The selection as a clip: its roots are the selected layers at their canvas positions,
    /// then any component an instance needs that was not selected. Hand it to
    /// ``PenClip/plan(into:at:onPage:)`` to paste it.
    public var clip: PenClip
    /// The visible Figma pages, each as a clip of its own layers, in Figma's order: what
    /// to paste onto separate Pen pages. ``clip`` holds all of them together, for a paste
    /// onto one page.
    public var pages: [Page]
    /// What the mapping could not carry, in document order.
    public var losses: [FigmaImportLoss]

    /// An import of `clip` with `pages` and `losses`.
    public init(clip: PenClip, pages: [Page] = [], losses: [FigmaImportLoss]) {
        self.clip = clip
        self.pages = pages
        self.losses = losses
    }

    /// One Figma page as a clip.
    public struct Page: Friendly {
        /// The page's name as Figma shows it.
        public var name: String
        /// The page's layers at their canvas positions, then every component those layers
        /// draw that the page does not itself select, so the clip is self-contained: a paste
        /// reuses a component the document already holds by fingerprint, so pasting the
        /// pages in order holds each once. A component selected on a later page than an
        /// instance of it is carried by the earlier page and also pasted with its own page,
        /// where a paste renames it. Paste it with ``PenClip/plan(into:at:onPage:)``,
        /// `onPage` the Pen page that stands for it.
        public var clip: PenClip

        /// A page named `name` whose layers are `clip`.
        public init(name: String, clip: PenClip) {
            self.name = name
            self.clip = clip
        }
    }
}
