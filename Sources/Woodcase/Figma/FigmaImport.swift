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
        /// The page's layers at their canvas positions, then the components the import
        /// carried that were not selected and that no earlier page uses: each is carried by
        /// the first page whose layers use it, so pasting the pages in order meets it once. Paste it with
        /// ``PenClip/plan(into:at:onPage:)``, `onPage` the Pen page that stands for it.
        public var clip: PenClip

        /// A page named `name` whose layers are `clip`.
        public init(name: String, clip: PenClip) {
            self.name = name
            self.clip = clip
        }
    }
}
