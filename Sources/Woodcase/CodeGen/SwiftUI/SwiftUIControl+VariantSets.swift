//
//  SwiftUIControl+VariantSets.swift
//  Woodcase
//

extension SwiftUIControl {
    /// The control of a variants set as its view struct sees it: the kind its role becomes,
    /// and the ``cases`` a caller picks among, which is every case any resting variant's
    /// control has. It carries no faces or effects: each resting variant draws its own, from
    /// its own control (``init(role:states:)`` over ``RestingVariant/states``).
    ///
    /// - Parameters:
    ///   - set: The set.
    ///   - role: The set's role; a set without one has no control.
    init?(merging set: VariantSetDefinition, role: ComponentRole?) {
        guard let role else { return nil }
        kind = Kind(role)
        faces = []
        effects = []
        skipped = []
        var cases: [String] = []
        for variant in set.variants {
            for name in SwiftUIControl(role: role, states: variant.states)?.cases ?? [] where !cases.contains(name) {
                cases.append(name)
            }
        }
        self.cases = cases
    }
}
