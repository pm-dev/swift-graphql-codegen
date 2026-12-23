import OrderedCollections

struct DocumentsResolver {
    private struct Usage {
        var decodingRequirements = ResolvedDocuments.DecodingRequirements()
        var usedTypes: Set<String> = []
    }

    let schema: Schema
    let documents: Documents
    let graphQLJS: GraphQLJS
    let minifyDocument: Bool
    let decodeResponses: Bool
    let decodeFragments: Bool

    func resolve() throws -> ResolvedDocuments {
        // All fragments can share a response object. Operations are independent
        // and can reuse aliases allocated by other operations.
        var reserved = documents.responseAliases
        let resolvedFragments = try resolveFragments(reserving: &reserved)
        let resolvedDocuments = try resolveDocuments(resolvedFragments: resolvedFragments, reserving: reserved)
        let usage = try usage(in: resolvedDocuments)
        return try ResolvedDocuments(
            documents: resolvedDocuments,
            requiresIndirectNullable: requiresIndirectNullable(in: usage.usedTypes),
            decodingRequirements: usage.decodingRequirements,
            usedTypes: usage.usedTypes
        )
    }

    private func resolveFragments(reserving reserved: inout Set<String>) throws -> [String: ResolvedFragment] {
        var resolvedFragments: [String: ResolvedFragment] = [:]
        for (name, fragment) in documents.referencedFragments.sorted(by: { $0.key < $1.key }) {
            let markers = FragmentMarkers(fragmentName: name, reserving: reserved)
            let selectionSet = try SelectionSetResolver(
                onType: schema.fragmentType(fragment.ast),
                selectionSet: fragment.ast.selectionSet,
                schema: schema,
                documents: documents,
                markers: markers
            ).resolve()
            reserved.formUnion(markers.allocated)
            resolvedFragments[name] = ResolvedFragment(
                fragment: fragment,
                sourceText: markers.applying(to: fragment.sourceText, startingAt: fragment.ast.loc.start),
                resolvedSelectionSet: selectionSet
            )
        }
        return resolvedFragments
    }

    private func resolveDocuments(
        resolvedFragments: [String: ResolvedFragment],
        reserving reserved: Set<String>
    ) throws -> [ResolvedDocument] {
        var expansion = FragmentExpansion(fragments: resolvedFragments)
        var responses: [ResolvedSelectionSet: ResolvedOperation.Response] = [:]
        var resolvedDocuments: [ResolvedDocument] = []
        for document in documents.documents {
            var resolvedDefinitions: [ResolvedDefinition] = []
            for definition in document.definitions {
                switch definition {
                case .operation(let operation):
                    let markers = FragmentMarkers(reserving: reserved)
                    let selectionSet = try SelectionSetResolver(
                        onType: .OBJECT(schema.operationType(operation)),
                        selectionSet: operation.ast.selectionSet,
                        schema: schema,
                        documents: documents,
                        markers: markers
                    ).resolve()
                    // Hash before planning. Nested interface cases can repeat the same
                    // child selection under every combination of ancestor cases.
                    let response: ResolvedOperation.Response
                    if let cached = responses[selectionSet] {
                        response = cached
                    } else {
                        response = try ResolvedOperation.Response(expansion.resolve(selectionSet).planningCases())
                        responses[selectionSet] = response
                    }
                    // An unconditional sibling can satisfy the same response key without
                    // satisfying a directive inside a separately decoded fragment.
                    var variables = fragmentDirectiveVariableNames(in: selectionSet)
                    let source = markers.applying(to: operation.sourceText, startingAt: operation.ast.loc.start)
                    let fragments = try operation.fragments.map { fragment in
                        let name = fragment.ast.name.value
                        guard let resolved = resolvedFragments[name] else {
                            throw Codegen.Error(description: "Unable to resolve fragment \(name)")
                        }
                        variables.formUnion(fragmentDirectiveVariableNames(in: resolved.resolvedSelectionSet))
                        return resolved.sourceText
                    }
                    let text = ([source] + fragments).joined(separator: "\n")
                    resolvedDefinitions.append(
                        .operation(
                            ResolvedOperation(
                                operation: operation,
                                documentText: minifyDocument ? try graphQLJS.canonicalize(text) : text,
                                response: response,
                                fragmentDirectiveVariableNames: variables
                            )
                        )
                    )
                case .fragment(let name):
                    guard let fragment = resolvedFragments[name] else { continue }
                    resolvedDefinitions.append(.fragment(try ResolvedFragment(
                        fragment: fragment.fragment,
                        sourceText: fragment.sourceText,
                        resolvedSelectionSet: expansion.resolve(name).planningCases()
                    )))
                }
            }
            resolvedDocuments.append(
                ResolvedDocument(document: document, resolvedDefinitions: resolvedDefinitions)
            )
        }
        return resolvedDocuments
    }

    private func fragmentDirectiveVariableNames(in selections: ResolvedSelectionSet) -> Set<String> {
        guard decodeResponses || decodeFragments else { return [] }
        var names: Set<String> = []
        for selection in selections.values {
            switch selection {
            case .fragmentSpread(_, let condition), .membership(_, let condition):
                names.formUnion(condition.directiveVariableNames)
            case .field(let field, _):
                if let nested = field.type.unwrappedMap() {
                    names.formUnion(fragmentDirectiveVariableNames(in: nested))
                }
            }
        }
        return names
    }

    private func usage(in resolvedDocuments: [ResolvedDocument]) throws -> Usage {
        var usage = Usage()
        var visited = Set<ResolvedOperation.Response.ID>()
        var selectionSets: [(ResolvedSelectionSet, Bool)] = []
        for resolvedDocument in resolvedDocuments {
            for definition in resolvedDocument.resolvedDefinitions {
                switch definition {
                case .operation(let resolvedOperation):
                    if visited.insert(resolvedOperation.response.id).inserted {
                        selectionSets.append((resolvedOperation.response.selectionSet, decodeResponses))
                    }
                    if resolvedOperation.requiresResponseDecodingContext {
                        usage.decodingRequirements.directiveVariables = true
                    }
                    for variableDefinition in resolvedOperation.operation.ast.variableDefinitions ?? [] {
                        try addUsedInputTypes(variableDefinition, to: &usage.usedTypes)
                    }
                case .fragment(let fragment): selectionSets.append((fragment.resolvedSelectionSet, decodeFragments))
                }
            }
        }

        while let (selectionSet, decodable) = selectionSets.popLast() {
            for selection in selectionSet.modelSelections {
                switch selection {
                case .fragmentSpread(_, let condition), .membership(_, let condition):
                    if decodable, condition.dependsOnAncestor() {
                        usage.decodingRequirements.ancestorTypenames = true
                    }
                case .field(let field, _):
                    switch field.type.leaf {
                    case .map(let nested): selectionSets.append((nested, decodable))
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
