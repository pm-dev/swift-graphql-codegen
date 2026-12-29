import Foundation
import OrderedCollections

struct DocumentsResolver {
    private struct Usage {
        var decodingRequirements = ResolvedDocuments.DecodingRequirements()
        var usedTypes: Set<String> = []
    }

    let loadedSchema: LoadedSchema
    let documents: Documents
    let graphQLJS: GraphQLJS
    let fragmentMode: Configuration.Output.Documents.FragmentMode
    let minifyDocument: Bool

    private var schema: Schema { loadedSchema.schema }

    func resolve() throws -> ResolvedDocuments {
        // All fragments can share a response object. Operations are independent
        // and can reuse aliases allocated by other operations.
        var reserved = documents.responseAliases
        let validator = DocumentsValidator(schemaJSON: loadedSchema.schemaJSON, documents: documents, graphQLJS: graphQLJS)
        var insertions: [URL: [FragmentMarkers.Insertion]] = [:]
        let resolvedFragments: [String: ResolvedFragment]
        do {
            resolvedFragments = try resolveFragments(reserving: &reserved, insertions: &insertions)
        } catch {
            // Prefer GraphQL diagnostics if invalid fields or types prevented rewriting.
            try validator.validate()
            throw error
        }
        // Only named fragment bodies contribute to reuse. Validate their wire selections
        // before expanding any spreads, which requires an acyclic graph.
        try validator.validate(insertions: insertions)
        let resolvedDocuments = try resolveDocuments(resolvedFragments: resolvedFragments, reserving: reserved)
        let usage = try usage(in: resolvedDocuments)
        return try ResolvedDocuments(
            documents: resolvedDocuments,
            requiresIndirectNullable: requiresIndirectNullable(in: usage.usedTypes),
            decodingRequirements: usage.decodingRequirements,
            usedTypes: usage.usedTypes,
        )
    }

    private func documentSource(_ source: String) throws -> String {
        minifyDocument ? try graphQLJS.canonicalize(source) : source
    }

    private func resolveFragments(
        reserving reserved: inout Set<String>,
        insertions: inout [URL: [FragmentMarkers.Insertion]],
    ) throws -> [String: ResolvedFragment] {
        var resolvedFragments: [String: ResolvedFragment] = [:]
        for (name, fragment) in documents.referencedFragments.sorted(by: { $0.key < $1.key }) {
            let markers = FragmentMarkers(fragmentName: name, reserving: reserved)
            let selectionSet = try SelectionSetResolver(
                onType: schema.fragmentType(fragment.ast),
                selectionSet: fragment.ast.selectionSet,
                schema: schema,
                documents: documents,
                markers: markers,
            ).resolve()
            reserved.formUnion(markers.allocated)
            let edits = markers.insertions(for: selectionSet)
            insertions[fragment.file, default: []].append(contentsOf: edits)
            let source = FragmentMarkers.applying(edits, to: fragment.sourceText, startingAt: fragment.ast.loc.start)
            resolvedFragments[name] = try ResolvedFragment(
                fragment: fragment,
                sourceText: documentSource(source),
                resolvedSelectionSet: selectionSet,
            )
        }
        return resolvedFragments
    }

    private func resolveDocuments(
        resolvedFragments: [String: ResolvedFragment],
        reserving reserved: Set<String>,
    ) throws -> [ResolvedDocument] {
        var expansion = FragmentExpansion(fragments: resolvedFragments, fragmentMode: fragmentMode)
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
                        markers: markers,
                    ).resolve()
                    // Keep the persisted document independent of Swift fragment projections.
                    let source = FragmentMarkers.applying(
                        markers.insertions(for: selectionSet),
                        to: operation.sourceText,
                        startingAt: operation.ast.loc.start,
                    )
                    let merged = try expansion.resolve(selectionSet)
                    let fragments = try operation.fragments.map { fragment in
                        let name = fragment.ast.name.value
                        guard let resolved = resolvedFragments[name] else {
                            throw Codegen.Error(description: "Unable to resolve fragment \(name)")
                        }
                        return resolved.sourceText
                    }
                    // Each definition ends in a closing brace, so minified
                    // fragments need no separator and can be reused verbatim.
                    let text = try ([documentSource(source)] + fragments).joined(separator: minifyDocument ? "" : "\n")
                    resolvedDefinitions.append(
                        .operation(
                            ResolvedOperation(
                                operation: operation,
                                documentText: text,
                                resolvedSelectionSet: merged.planningCases(),
                                directiveVariableNames: directiveVariableNames(in: merged, fragments: resolvedFragments),
                            ),
                        ),
                    )
                case .fragment(let name):
                    guard fragmentMode.generatesProjections, let fragment = resolvedFragments[name] else { continue }
                    resolvedDefinitions.append(.fragment(fragment))
                }
            }
            resolvedDocuments.append(
                ResolvedDocument(document: document, resolvedDefinitions: resolvedDefinitions),
            )
        }
        // A fragment can precede its first use, including in a different file.
        guard fragmentMode.generatesProjections else { return resolvedDocuments }
        return resolvedDocuments.map { document in
            let definitions = document.resolvedDefinitions.compactMap { definition -> ResolvedDefinition? in
                guard case .fragment(let fragment) = definition else { return definition }
                return expansion.projection(for: fragment).map(ResolvedDefinition.fragment)
            }
            return ResolvedDocument(document: document.document, resolvedDefinitions: definitions)
        }
    }

    private func directiveVariableNames(
        in selections: ResolvedSelectionSet,
        fragments: [String: ResolvedFragment],
    ) -> Set<String> {
        var names: Set<String> = []
        var visited: Set<String> = []
        func collect(_ selections: ResolvedSelectionSet) {
            for selection in selections.values {
                names.formUnion(selection.condition.directiveVariableNames)
                switch selection {
                case .field(let field, _):
                    if let nested = field.type.unwrappedMap() { collect(nested) }
                case .fragmentSpread(let name, _):
                    // A standalone fragment can need a directive that a merged field no longer uses.
                    if visited.insert(name).inserted, let fragment = fragments[name] {
                        collect(fragment.resolvedSelectionSet)
                    }
                case .membership: break
                }
            }
        }
        collect(selections)
        return names
    }

    private func usage(in resolvedDocuments: [ResolvedDocument]) throws -> Usage {
        var usage = Usage()
        var selectionSets: [ResolvedSelectionSet] = []
        for resolvedDocument in resolvedDocuments {
            for definition in resolvedDocument.resolvedDefinitions {
                switch definition {
                case .operation(let resolvedOperation):
                    selectionSets.append(resolvedOperation.resolvedSelectionSet)
                    if resolvedOperation.requiresResponseDecodingContext {
                        usage.decodingRequirements.directiveVariables = true
                    }
                    for variableDefinition in resolvedOperation.operation.ast.variableDefinitions ?? [] {
                        try addUsedInputTypes(variableDefinition, to: &usage.usedTypes)
                    }
                case .fragment(let fragment): selectionSets.append(fragment.resolvedSelectionSet)
                }
            }
        }

        while let selectionSet = selectionSets.popLast() {
            for selection in selectionSet.modelSelections {
                if selection.condition.dependsOnAncestor() {
                    usage.decodingRequirements.ancestorMarkers = true
                }
                if case .field(let field, _) = selection {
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
        to usedTypes: inout Set<String>,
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
