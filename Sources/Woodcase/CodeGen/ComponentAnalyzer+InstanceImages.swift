//
//  ComponentAnalyzer+InstanceImages.swift
//  Woodcase
//

extension ComponentAnalyzer {
    /// Types a prop that reads a paint as an image when the document's instances pass one,
    /// whatever paint the component draws there itself.
    ///
    /// The component's own paint types its prop (``inferPropType(from:field:)``), and a
    /// thumbnail that is a gray placeholder in the component is a color prop even though
    /// every instance passes a picture. An instance that gives the node an image fill is
    /// what the prop is for, so the prop becomes an image prop with no default: the
    /// component's own paint is what an instance that passes nothing draws.
    ///
    /// - Parameters:
    ///   - components: The components, whose color props this retypes.
    ///   - nodes: Every node of the document, among them the instances.
    static func typeImageProps(of components: inout [ComponentDefinition], from nodes: [PenNode]) {
        var passed: [String: Set<String>] = [:]
        for node in nodes {
            guard case let .ref(data) = node.kind else { continue }
            for (id, override) in data.descendants ?? [:] where isImage(override.properties["fill"]) {
                passed[data.ref, default: []].insert(id)
            }
            if isImage(data.rootOverrides?["fill"]) {
                passed[data.ref, default: []].insert(data.ref)
            }
        }
        for index in components.indices {
            if components[index].isVariantSet {
                typeImageProps(ofSet: &components[index], passed: passed)
                continue
            }
            guard let targets = passed[components[index].id] else { continue }
            for prop in components[index].props.indices {
                let definition = components[index].props[prop]
                guard definition.type == .color, let target = definition.targetNodeID, targets.contains(target) else { continue }
                components[index].props[prop].type = .imageURL
                components[index].props[prop].defaultValue = nil
            }
        }
    }

    /// Whether an override's `fill` is an image paint.
    private static func isImage(_ fill: AnyCodable?) -> Bool {
        guard case let .dictionary(paint)? = fill, case .string("image")? = paint["type"] else { return false }
        return true
    }
}
