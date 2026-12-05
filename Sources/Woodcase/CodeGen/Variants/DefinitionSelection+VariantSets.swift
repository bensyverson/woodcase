//
//  DefinitionSelection+VariantSets.swift
//  Woodcase
//

extension DefinitionSelection {
    /// The selection as an emitter that does not emit variants sets reads it: the sets left
    /// out of ``components``, and a set asked for drawn as a view of its node, as it was
    /// before sets were components.
    ///
    /// The views are named again, since a view's name must differ from every component's
    /// and the sets are no longer among them.
    func droppingVariantSets() -> DefinitionSelection {
        guard components.contains(where: \.isVariantSet) else { return self }
        let plain = components.filter { !$0.isVariantSet }
        let roots: [PenNode] = entries.compactMap { entry in
            switch entry {
            case let .view(page): page.sourceNode
            case let .component(component): component.isVariantSet ? component.sourceNode : nil
            }
        }
        let views = PageAnalyzer.pages(drawnFrom: roots, componentNames: Set(plain.map(\.name)))
        let viewsByID = Dictionary(views.map { ($0.id, $0) }) { first, _ in first }
        let kept: [Entry] = entries.compactMap { entry in
            switch entry {
            case let .view(page): viewsByID[page.id].map { .view($0) } ?? entry
            case let .component(component): component.isVariantSet ? viewsByID[component.id].map { .view($0) } : entry
            }
        }
        return DefinitionSelection(components: plain, entries: kept)
    }
}
