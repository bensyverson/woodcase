//
//  ComponentAnalyzer+VariantSetProps.swift
//  Woodcase
//

extension ComponentAnalyzer {
    /// A prop as `codegen.props` writes it: its name and the path it reads.
    struct DeclaredProp: Friendly {
        /// The prop name.
        var name: String
        /// The path as written (``PropPath``).
        var path: String
    }

    /// The props a node's `codegen.props` declares, in prop-name order; `nil` when it has
    /// none at all, so the set falls back to its first variant's.
    static func declaredProps(of node: PenNode) -> [DeclaredProp]? {
        guard case let .dictionary(declared)? = node.common.metadata?[woodcase: .props] else { return nil }
        return declared.compactMap { name, path in
            guard case let .string(path) = path else { return nil }
            return DeclaredProp(name: name, path: path)
        }.sorted { $0.name < $1.name }
    }

    /// The set's props, each typed from the first variant where its path resolves; a path
    /// that resolves in none is dropped with a problem.
    static func typedProps(
        _ declared: [DeclaredProp], in trees: [PenNode], problems: inout [VariantSetProblem], setID: String
    ) -> [PropDefinition] {
        var props: [PropDefinition] = []
        for prop in declared {
            let found = trees.lazy.compactMap { tree -> PropDefinition? in
                let (target, field) = resolveProp(prop.path, from: tree)
                guard let target else { return nil }
                let (type, defaultValue) = inferPropType(from: target, field: field)
                return PropDefinition(
                    name: prop.name, path: prop.path, type: type, defaultValue: defaultValue, targetNodeID: target.id
                )
            }.first
            if let found {
                props.append(found)
            } else {
                problems.append(VariantSetProblem(
                    nodeID: setID,
                    message: "prop \"\(prop.name)\" reads \"\(prop.path)\", which no variant has, so it is dropped"
                ))
            }
        }
        return props.sorted { $0.name < $1.name }
    }

    /// The set's props bound in one variant's tree by name path: the set's type for each,
    /// this tree's node as the target and this node's own value as the default.
    static func boundProps(_ declared: [DeclaredProp], to tree: PenNode, typed: [String: PropDefinition]) -> [PropDefinition] {
        declared.compactMap { prop in
            guard let typed = typed[prop.name] else { return nil }
            let (target, field) = resolveProp(prop.path, from: tree)
            guard let target else { return nil }
            let inferred = inferPropType(from: target, field: field)
            return PropDefinition(
                name: prop.name, path: prop.path, type: typed.type,
                defaultValue: inferred.type == typed.type ? inferred.defaultValue : nil, targetNodeID: target.id
            )
        }.sorted { $0.name < $1.name }
    }

    /// Types a set's color props as image props where an instance passes an image fill to
    /// the node they read in any variant, as ``typeImageProps(of:from:)`` does for a plain
    /// component, and keeps every copy of the prop in step.
    ///
    /// - Parameters:
    ///   - set: The set's component.
    ///   - targets: The node ids instances give an image fill, by the id of what they name.
    static func typeImageProps(ofSet set: inout ComponentDefinition, passed targets: [String: Set<String>]) {
        guard var definition = set.variantSet else { return }
        let keys = [set.id] + definition.members.map(\.id)
        let given = keys.reduce(into: Set<String>()) { $0.formUnion(targets[$1] ?? []) }
        let rootGiven = keys.contains { targets[$0]?.contains($0) == true }
        func names(in props: [PropDefinition]) -> Set<String> {
            Set(props.filter { prop in
                prop.type == .color && (prop.targetNodeID.map(given.contains) == true || (rootGiven && prop.path.isEmpty))
            }.map(\.name))
        }
        let retyped = names(in: set.props).union(definition.members.flatMap { names(in: $0.props) })
        guard !retyped.isEmpty else { return }
        func retype(_ props: inout [PropDefinition]) {
            for index in props.indices where retyped.contains(props[index].name) && props[index].type == .color {
                props[index].type = .imageURL
                props[index].defaultValue = nil
            }
        }
        retype(&set.props)
        for index in definition.members.indices {
            retype(&definition.members[index].props)
        }
        for index in definition.variants.indices {
            retype(&definition.variants[index].node.props)
            for (key, var node) in definition.variants[index].stateNodes {
                retype(&node.props)
                definition.variants[index].stateNodes[key] = node
            }
        }
        set.variantSet = definition
    }
}
