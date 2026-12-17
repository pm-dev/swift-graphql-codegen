import OrderedCollections

struct DocumentsResolver {
    private struct Usage {
        var fulfilledFragments: Set<String> = []
        var hasMutation = false
        var hasSubscription = false
        var requiresResponseDecodingContext = false
        var usedTypes: Set<String> = []
    }

    let schema: Schema
    let documents: Documents
    let graphQLJS: GraphQLJS
    let minifyDocument: Bool

    func resolve() throws -> ResolvedDocuments {
        let usedFragments = try usedFragments()
        let resolvedFragments = try resolveFragments(usedFragments)
        let resolvedDocuments = try resolveDocuments(resolvedFragments: resolvedFragments)
        let usage = try usage(in: resolvedDocuments, resolvedFragments: resolvedFragments)
        return try ResolvedDocuments(
            documents: resolvedDocuments,
            fulfilledFragments: usage.fulfilledFragments,
            hasMutation: usage.hasMutation,
            hasSubscription: usage.hasSubscription,
            requiresIndirectNullable: requiresIndirectNullable(in: usage.usedTypes),
            requiresResponseDecodingContext: usage.requiresResponseDecodingContext,
            usedTypes: usage.usedTypes
        )
    }

    private func usedFragments() throws -> [String: Document.Fragment] {
        var selectionSets: [GraphQLAST.SelectionSet] = []
        for document in documents.documents {
            for definition in document.definitions {
                switch definition {
                case .operation(let operation): selectionSets.append(operation.ast.selectionSet)
                case .fragment: break
                }
            }
        }
        var usedFragments: [String: Document.Fragment] = [:]
        while let selectionSet = selectionSets.popLast() {
            for selection in selectionSet.selections {
                switch selection {
                case .field(let field):
                    if let selectionSet = field.selectionSet {
                        selectionSets.append(selectionSet)
                    }
                case .fragmentSpread(let fragmentSpread):
                    let fragmentSpreadName = fragmentSpread.name.value
                    guard usedFragments[fragmentSpreadName] == nil else { continue }
                    let fragment = try documents.fragment(fragmentSpreadName)
                    usedFragments[fragmentSpreadName] = fragment
                    selectionSets.append(fragment.ast.selectionSet)
                case .inlineFragment(let inlineFragment):
                    selectionSets.append(inlineFragment.selectionSet)
                }
            }
        }
        return usedFragments
    }

    private func resolveFragments(
        _ usedFragments: [String: Document.Fragment]
    ) throws -> [String: ResolvedFragment] {
        var resolvedFragments: [String: ResolvedFragment] = [:]
        for (name, fragment) in usedFragments.sorted(by: { $0.key < $1.key }) {
            let markers = FragmentMarkers(fragmentName: name)
            let selectionSet = try SelectionSetResolver(
                onType: schema.fragmentType(fragment.ast),
                selectionSet: fragment.ast.selectionSet,
                schema: schema,
                documents: documents,
                markers: markers
            ).resolve()
            resolvedFragments[name] = ResolvedFragment(
                fragment: fragment,
                sourceText: markers.applying(to: fragment.sourceText, startingAt: fragment.ast.loc.start),
                resolvedSelectionSet: selectionSet
            )
        }
        return resolvedFragments
    }

    private func resolveDocuments(
        resolvedFragments: [String: ResolvedFragment]
    ) throws -> [ResolvedDocument] {
        var resolvedDocuments: [ResolvedDocument] = []
        for document in documents.documents {
            var resolvedDefinitions: [ResolvedDefinition] = []
            for definition in document.definitions {
                switch definition {
                case .operation(let operation):
                    let markers = FragmentMarkers()
                    let selectionSet = try SelectionSetResolver(
                        onType: .OBJECT(schema.operationType(operation)),
                        selectionSet: operation.ast.selectionSet,
                        schema: schema,
                        documents: documents,
                        markers: markers
                    ).resolve()
                    let source = markers.applying(to: operation.sourceText, startingAt: operation.ast.loc.start)
                    let fragments = try operation.fragments.map { fragment in
                        let name = fragment.ast.name.value
                        guard let resolved = resolvedFragments[name] else {
                            throw Codegen.Error(description: "Unable to resolve fragment \\(name)")
                        }
                        return resolved.sourceText
                    }
                    let text = ([source] + fragments).joined(separator: "\n")
                    resolvedDefinitions.append(
                        .operation(
                            ResolvedOperation(
                                operation: operation,
                                documentText: minifyDocument ? try graphQLJS.canonicalize(text) : text,
                                resolvedSelectionSet: selectionSet,
                                fragmentDirectiveVariableNames: fragmentDirectiveVariableNames(
                                    in: selectionSet,
                                    resolvedFragments: resolvedFragments
                                )
                            )
                        )
                    )
                case .fragment(let name):
                    guard let fragment = resolvedFragments[name] else { continue }
                    resolvedDefinitions.append(.fragment(fragment))
                }
            }
            resolvedDocuments.append(
                ResolvedDocument(document: document, resolvedDefinitions: resolvedDefinitions)
            )
        }
        return resolvedDocuments
    }

    private func fragmentDirectiveVariableNames(
        in selectionSet: ResolvedSelectionSet,
        resolvedFragments: [String: ResolvedFragment]
    ) -> Set<String> {
        var names: Set<String> = []
        var selectionSets = [selectionSet]
        var visitedFragments: Set<String> = []
        while let selectionSet = selectionSets.popLast() {
            for selection in selectionSet.values {
                switch selection {
                case .fragmentSpread(let name, let condition):
                    names.formUnion(condition.directiveVariableNames)
                    guard visitedFragments.insert(name).inserted,
                          let fragment = resolvedFragments[name] else { continue }
                    selectionSets.append(fragment.resolvedSelectionSet)
                case .field(let field, _):
                    if let nestedSelectionSet = field.type.unwrappedMap() {
                        selectionSets.append(nestedSelectionSet)
                    }
                }
            }
        }
        return names
    }

    private func usage(
        in resolvedDocuments: [ResolvedDocument],
        resolvedFragments: [String: ResolvedFragment]
    ) throws -> Usage {
        var usage = Usage()
        var selectionSets: [ResolvedSelectionSet] = []
        for resolvedDocument in resolvedDocuments {
            for definition in resolvedDocument.resolvedDefinitions {
                switch definition {
                case .operation(let resolvedOperation):
                    selectionSets.append(resolvedOperation.resolvedSelectionSet)
                    usage.requiresResponseDecodingContext = usage.requiresResponseDecodingContext ||
                        resolvedOperation.requiresResponseDecodingContext
                    for variableDefinition in resolvedOperation.operation.ast.variableDefinitions ?? [] {
                        try addUsedInputTypes(variableDefinition, to: &usage.usedTypes)
                    }
                    switch resolvedOperation.operation.ast.operation {
                    case .mutation: usage.hasMutation = true
                    case .query: break
                    case .subscription: usage.hasSubscription = true
                    }
                case .fragment: break
                }
            }
        }

        while let selectionSet = selectionSets.popLast() {
            for selection in selectionSet.values {
                switch selection {
                case .fragmentSpread(let name, let condition):
                    if condition.dependsOnAncestorTypename() {
                        usage.requiresResponseDecodingContext = true
                    }
                    guard usage.fulfilledFragments.insert(name).inserted else { continue }
                    let resolvedFragment = resolvedFragments[name]!
                    selectionSets.append(resolvedFragment.resolvedSelectionSet)
                case .field(let field, _):
                    switch field.type.leaf {
                    case .map(let nested): selectionSets.append(nested)
                    case .scalar(let name): usage.usedTypes.insert(name)
                    }
                }
            }
        }

        return usage
    }

    private func addUsedInputTypes(
        _ variableDefinition: GraphQLAST.VariableDefinition,
        to usedTypes: inout Set<String>
    ) throws {
        var inputTypes = try [schema.inputType(variableDefinition)]
        while let inputType = inputTypes.popLast() {
            switch inputType.value {
            case .SCALAR(let scalar): usedTypes.insert(scalar.ast.name)
            case .ENUM(let `enum`): usedTypes.insert(`enum`.ast.name)
            case .INPUT_OBJECT(let inputObject):
                guard usedTypes.insert(inputObject.ast.name).inserted else { continue }
                try inputTypes.append(contentsOf: inputObject.ast.inputFields.map { try schema.inputType($0) })
            case .LIST(let innerType): inputTypes.append(innerType)
            }
        }
    }

    private func requiresIndirectNullable(in usedTypes: Set<String>) throws -> Bool {
        var visiting: Set<String> = []
        var visited: Set<String> = []

        func hasCycle(in inputObject: Schema.InputObject) throws -> Bool {
            let name = inputObject.ast.name
            guard !visited.contains(name) else { return false }
            guard visiting.insert(name).inserted else { return true }
            defer { visiting.remove(name) }

            for field in inputObject.ast.inputFields {
                guard case .INPUT_OBJECT(let nestedInputObject) = try schema.inputType(field).value else {
                    continue
                }
                if try hasCycle(in: nestedInputObject) { return true }
            }

            visited.insert(name)
            return false
        }

        for name in usedTypes {
            guard let inputObject = schema.typeCache.inputObjects[name] else { continue }
            if try hasCycle(in: inputObject) { return true }
        }

        return false
    }
}
