import OrderedCollections

struct SelectionSetResolver {
    private enum TypeCondition {
        case abstract(Set<String>)
        case always
        case typename(String)

        var isAbstract: Bool {
            if case .abstract = self { return true }
            return false
        }

        var condition: SelectionCondition {
            switch self {
            case .abstract(let names): .abstract(names)
            case .typename(let name): .typename(name)
            case .always: .always
            }
        }
    }

    let onType: Schema.SelectionSet
    let selectionSet: GraphQLAST.SelectionSet
    let schema: Schema
    let documents: Documents
    let markers: FragmentMarkers
    var hasAbstractAncestor = false
    var inheritedDirectives: SelectionCondition = .always

    /// Ensure field ordering matches response ordering by following a similar algorithm to:
    /// https://spec.graphql.org/September2026/#sec-Field-Collection
    func resolve() throws -> ResolvedSelectionSet {
        var refinements = OrderedDictionary<String, SelectionCondition>()
        var result = try collect(
            refinements: &refinements,
            selectionSet: selectionSet,
            onType: onType,
            typeCondition: .always,
            directiveCondition: .always,
        )
        if !refinements.isEmpty {
            if result["__typename"]?.condition != .always {
                markers.selectTypename(in: selectionSet)
            }
            let discriminator = ResolvedField(
                refinements: refinements,
                type: .scalar(typeName: "String", isEnum: false),
                coordinatesByDeprecationReason: [:],
                description: nil,
            )
            try result.addSelection(.field(discriminator, condition: .always), responseKey: "__typename")
        }
        return result
    }

    private func collect(
        refinements: inout OrderedDictionary<String, SelectionCondition>,
        selectionSet: GraphQLAST.SelectionSet,
        onType: Schema.SelectionSet,
        typeCondition: TypeCondition,
        directiveCondition: SelectionCondition,
    ) throws -> ResolvedSelectionSet {
        var resolvedSelectionSet = ResolvedSelectionSet()
        var markerByType: [String: String] = [:]
        for selection in selectionSet.selections {
            let directives = SelectionCondition.all(
                [directiveCondition, self.directiveCondition(for: selection)],
            )
            // A separate named fragment can supply the same object even when this path is skipped.
            let fragmentDirectives = SelectionCondition.all([inheritedDirectives, directives])
            switch selection {
            case .field(let field):
                if field.name.value == "__schema" || field.name.value == "__type" {
                    throw Codegen.Error(description: """
                    Schema introspection field '\(field.name.value)' is unsupported in generated client operations.
                    Use a schema source to load the schema during code generation.
                    """)
                }
                guard field.alias?.value != "__typename" else {
                    throw Codegen.Error(description: "The response key '__typename' is reserved for the __typename field.")
                }
                let resolvedField = field.name.value == "__typename" ? ResolvedField(
                    type: .scalar(typeName: "String", isEnum: false),
                    coordinatesByDeprecationReason: [:],
                    description: nil,
                ) : try FieldResolver(
                    fieldSelection: field,
                    fieldSchema: onType.field(field),
                    schema: schema,
                    schemaCoordinate: .member(type: onType.name, member: field.name.value),
                    documents: documents,
                    markers: markers,
                    hasAbstractAncestor: hasAbstractAncestor || typeCondition.isAbstract,
                    fragmentDirectives: fragmentDirectives,
                ).resolve()
                let condition = SelectionCondition.all([typeCondition.condition, directives])
                try resolvedSelectionSet.addSelection(
                    .field(resolvedField, condition: condition),
                    responseKey: field.responseKey,
                )
            case .fragmentSpread(let fragmentSpread):
                let fragmentName = fragmentSpread.name.value
                // Spread syntax cannot collide with a GraphQL field name or alias.
                let fragmentResponseKey = "..." + fragmentName
                let fragment = try documents.fragment(fragmentName)
                let fragmentType = try schema.fragmentType(fragment.ast)
                let fragmentTypeCondition = nestedTypeCondition(
                    typeCondition,
                    fragmentType: fragmentType,
                    onType: onType,
                )
                if case .typename(let concrete) = fragmentTypeCondition { refinements[concrete] = .always }
                let match: SelectionCondition
                if hasAbstractAncestor || fragmentTypeCondition.isAbstract {
                    // Let the server decide membership, including for types added after generation.
                    let key = markerByType[fragmentType.name] ?? markers.add(
                        before: fragmentSpread,
                        on: fragmentType.name,
                    )
                    markerByType[fragmentType.name] = key
                    if case .abstract(let types) = fragmentTypeCondition, !hasAbstractAncestor {
                        match = .marker(key, matching: types)
                    } else {
                        match = .marker(key, matching: nil)
                    }
                } else {
                    match = fragmentTypeCondition.condition
                }
                try resolvedSelectionSet.addSelection(
                    .fragmentSpread(fragmentName, condition: .all([match, fragmentDirectives])),
                    responseKey: fragmentResponseKey,
                )
            case .inlineFragment(let inlineFragment):
                let fragmentType = try schema.fragmentType(inlineFragment) ?? onType
                let nested = nestedTypeCondition(typeCondition, fragmentType: fragmentType, onType: onType)
                if case .typename(let concrete) = nested { refinements[concrete] = .always }
                let fragmentGroupedSelections = try collect(
                    refinements: &refinements,
                    selectionSet: inlineFragment.selectionSet,
                    onType: fragmentType,
                    typeCondition: nested,
                    directiveCondition: directives,
                )
                try resolvedSelectionSet.merge(fragmentGroupedSelections) { try $0.merging(with: $1) }
            }
        }
        return resolvedSelectionSet
    }

    private func directiveCondition(for selection: GraphQLAST.Selection) -> SelectionCondition {
        let conditions = selection.directives.map { directive -> SelectionCondition in
            let name = directive.name.value
            guard name == "include" || name == "skip",
                  let argument = directive.arguments?.first(where: { $0.name.value == "if" }) else {
                return .always
            }
            switch argument.value {
            case .boolean(let boolean):
                let included = name == "include" ? boolean.value : !boolean.value
                return included ? .always : .never
            case .variable(let variable):
                return name == "include" ? .include(variable.name.value) : .skip(variable.name.value)
            default:
                return .always
            }
        }
        return SelectionCondition.all(conditions)
    }

    private func nestedTypeCondition(
        _ inherited: TypeCondition,
        fragmentType: Schema.SelectionSet,
        onType: Schema.SelectionSet,
    ) -> TypeCondition {
        guard !schema.isFragment(fragmentType, alwaysFulfilledBy: onType) else {
            return inherited
        }
        let possibleTypes: Set<String>
        switch fragmentType {
        case .OBJECT(let object):
            if case .abstract(let names) = inherited, !names.contains(object.ast.name) {
                return .abstract([])
            }
            return .typename(object.ast.name)
        case .INTERFACE(let interface):
            possibleTypes = Set(schema.typeCache.objects.values.compactMap { object in
                object.implements.contains(interface.ast.name) ? object.ast.name : nil
            })
        case .UNION(let union):
            possibleTypes = union.possibleTypes
        }
        if case .abstract(let names) = inherited {
            return .abstract(names.intersection(possibleTypes))
        }
        return .abstract(possibleTypes)
    }
}

extension ResolvedSelectionSet {
    mutating func addSelection(_ selection: ResolvedSelection, responseKey: String) throws {
        if let existing = self[responseKey] {
            self[responseKey] = try existing.merging(with: selection)
        } else {
            self[responseKey] = selection
        }
    }
}
