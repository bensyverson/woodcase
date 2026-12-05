//
//  VariantChoice.swift
//  Woodcase
//

import Foundation

/// What an instance picks its variant from: the variants set its `variant` reaches, the
/// set's axes, and the values the instance asks for, as Pen resolves them
/// (``EditableDocument/variantChoice(ofInstance:)``).
///
/// A variant picker reads its menus from here and writes a pick with
/// ``writes(choosing:forAxis:)`` through ``EditPlanner/plan(_:routedAt:in:)``:
///
/// ```swift
/// if let choice = document.variantChoice(ofInstance: "Chip") {
///     let current = choice.asked["size"]              // what the menu shows
///     let writes = choice.writes(choosing: "l", forAxis: "size")
///     let plan = try EditPlanner.plan(.set(writes), routedAt: .node(id: "Chip"), in: document)
/// }
/// ```
public struct VariantChoice: Friendly {
    /// How an instance's `ref` reaches the set.
    public enum Reach: String, Friendly {
        /// The `ref` names the set.
        case set

        /// The `ref` names an alias — a reusable `ref` — whose chain reaches the set, or one
        /// of its variants. The instance's `variant`, when it writes one, replaces the
        /// alias's whole.
        case alias

        /// The `ref` names one variant of the set, which Pen reads as the set asking that
        /// variant's values, replacing any `variant` the `ref` writes. A pick names the set
        /// instead (``writes(choosing:forAxis:)``).
        case variant
    }

    /// One axis of the set.
    public struct Axis: Friendly {
        /// The axis's name, such as `size`.
        public let name: String

        /// The values it declares, the first the default.
        public let values: [String]

        /// Creates an axis.
        ///
        /// - Parameters:
        ///   - name: The axis's name.
        ///   - values: Its values, the first the default.
        public init(name: String, values: [String]) {
            self.name = name
            self.values = values
        }
    }

    /// The set's node id, prefixed (`L:Kit`) for an imported set.
    public let setID: String

    /// How the instance's `ref` reaches the set.
    public let reach: Reach

    /// The set's axes, by name: a set's axes are read as a map, which keeps no order, so
    /// the file's order is not known.
    public let axes: [Axis]

    /// The `variant` in force, before it is resolved: the instance's own, else the nearest
    /// alias's on the way to the set; the variant's values when the `ref`, or an alias, names
    /// one variant. `nil` when nothing on the way asks.
    public let requested: [String: String]?

    /// Each axis's value as Pen resolves it: the value ``requested`` gives when the set
    /// declares it, else the axis's first.
    public let asked: [String: String]

    /// The variant the instance draws: the first whose values ``asked`` meets, else the
    /// set's first; `nil` for a set with no variants.
    public let drawnVariantID: String?

    /// Reads a choice off a set.
    ///
    /// - Parameters:
    ///   - setID: The set's id.
    ///   - set: The set's axes and variants.
    ///   - reach: How the `ref` reaches it.
    ///   - requested: The `variant` in force.
    init(setID: String, set: ComponentVariantSet, reach: Reach, requested: [String: String]?) {
        self.setID = setID
        self.reach = reach
        axes = set.axes.keys.sorted().map { Axis(name: $0, values: set.axes[$0] ?? []) }
        self.requested = requested
        asked = set.asked(by: requested)
        drawnVariantID = set.variant(asking: requested)
    }

    /// The property writes that pick `value` for `axis` on the instance: the ``requested``
    /// values the set declares, with that one set, as the instance's `kind.variant` — and,
    /// for a `ref` naming one variant, `kind.ref` naming the set, the form Pen loads it in,
    /// since a `variant` on a `ref` to a variant is refused. A value the set does not
    /// declare is written as given, for the planner to refuse.
    ///
    /// - Parameters:
    ///   - value: The value picked.
    ///   - axis: The axis's name.
    /// - Returns: The writes, by property path, for ``EditIntent/set(_:)`` at the instance.
    public func writes(choosing value: String, forAxis axis: String) -> [String: AnyCodable] {
        var variant = (requested ?? [:]).filter { entry in
            axes.contains { $0.name == entry.key && $0.values.contains(entry.value) }
        }
        variant[axis] = value
        let encoded = AnyCodable.dictionary(variant.mapValues { AnyCodable.string($0) })
        switch reach {
        case .set, .alias:
            return [Self.variantPath: encoded]
        case .variant:
            return [Self.refPath: .string(setID), Self.variantPath: encoded]
        }
    }

    /// The property path of an instance's `variant`.
    static let variantPath = NodePropertyCodec.kindPrefix + "variant"

    /// The property path of the component an instance names.
    static let refPath = NodePropertyCodec.kindPrefix + "ref"
}
