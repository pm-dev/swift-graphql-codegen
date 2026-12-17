import Foundation

struct SwiftOutputValidator {
    private struct NestedTypeSource {
        let description: String
        let responseKey: String?
    }

    private static let enumWrapper = SwiftTypeIdentifier(swiftName: "GraphQLEnum")

    private let outputPlan: CodegenOutputPlan
    private let schemaTypeNames: Set<SwiftTypeIdentifier>

    private var configuration: Configuration {
        outputPlan.configuration
    }

    init(outputPlan: CodegenOutputPlan) {
        self.outputPlan = outputPlan
        self.schemaTypeNames = Set(outputPlan.schemaWriter.topLevelDeclarations.map(\.name))
    }

    func validate() throws {
        try validateTopLevelDeclarations()
        try validateSchemaTypes()
        try validateDocumentScopes()
    }

    private func validateTopLevelDeclarations() throws {
        var declarationByTypeName: [SwiftTypeIdentifier: GeneratedTypeDeclaration] = [:]
        for declaration in outputPlan.topLevelDeclarations {
            let name = declaration.name.unescaped
            if name == "String" || name == "Int" {
                throw Codegen.Error(description: """
                Generated type '\(name)' shadows Swift.\(name) in generated support code.
                Rename the fragment or schema type.
                """)
            }
            if let conflictingDeclaration = declarationByTypeName[declaration.name] {
                throw conflictingTopLevelDeclarationsError(
                    declaration,
                    conflictingDeclaration: conflictingDeclaration
                )
            }
            declarationByTypeName[declaration.name] = declaration
        }
    }

    private func validateSchemaTypes() throws {
        let output = configuration.output
        for plan in outputPlan.schemaWriter.typePlans {
            switch plan {
            case .enum(let type):
                try validateEnum(type)
            case .scalar(let scalar):
                let name = scalar.ast.name
                let target = SchemaScalarBuilder(scalar: scalar).aliasTarget(in: output)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if target == name || target == "`\(name)`" {
                    throw Codegen.Error(description: """
                    Scalar '\(name)' generates a typealias that references itself.
                    Set prefix: true on the mapping's module or use a different Swift type name.
                    """)
                }
            case .inputObject(let input) where input.ast.isOneOf && input.ast.inputFields.isEmpty:
                throw Codegen.Error(description: """
                @oneOf input '\(input.ast.name)' has no fields to generate.
                Include deprecated fields or add a non-deprecated field to the schema.
                """)
            case .inputObject(let input):
                try validateInput(input)
            }
        }
    }

    private func validateInput(_ input: Schema.InputObject) throws {
        let output = configuration.output
        let decodes = output.schema.inputObjects.conformances.contains { SwiftConformanceName(source: $0).includesDecodable }
        for field in input.ast.inputFields {
            let type = field.type.typeName
            let usesSupport = input.ast.isOneOf
                ? type.required.usesNullableWrapper
                : type.usesNullableWrapper || field.defaultValue != nil
            guard usesSupport else { continue }
            if decodes {
                throw Codegen.Error(description: """
                Input '\(input.ast.name).\(field.name)' uses an encode-only nullable or default-value wrapper.
                Remove Decodable or replace Codable with Encodable in schema.inputObjects.conformances.
                """)
            }
            if output.schema.accessLevel == .public, output.support.accessLevel == .internal {
                throw Codegen.Error(description: """
                Public input '\(input.ast.name).\(field.name)' exposes an internal support type.
                Set support.accessLevel to public or make the schema internal.
                """)
            }
        }
    }

    private func validateEnum(_ type: Schema.Enum) throws {
        let name = type.ast.name
        guard !type.ast.enumValues.isEmpty else {
            throw Codegen.Error(description: """
            Enum '\(name)' has no cases to generate. Swift raw-value enums require at least one case.
            Include deprecated values or add a non-deprecated value to the schema.
            """)
        }

        let conversion = configuration.output.schema.enums.caseConversion
        var graphQLValueByCaseName: [String: String] = [:]
        for value in type.ast.enumValues {
            let caseName = conversion?.convert(value.name) ?? value.name
            // GraphQL names already contain only ASCII letters, digits and underscores.
            guard let first = caseName.first, !first.isNumber else {
                throw Codegen.Error(description: """
                GraphQL value '\(name).\(value.name)' produces an invalid Swift enum case '\(caseName)'.
                Change the enum case conversion or rename the GraphQL value.
                """)
            }
            if conversion != nil,
               let conflictingValue = graphQLValueByCaseName.updateValue(value.name, forKey: caseName) {
                throw enumCaseNameConflictError(
                    enumName: name,
                    graphQLValue: value.name,
                    conflictingGraphQLValue: conflictingValue,
                    caseName: caseName
                )
            }
        }
    }

    private func validateDocumentScopes() throws {
        for documentPlan in outputPlan.documentsWriter.documentPlans {
            for definition in documentPlan.definitions {
                switch definition {
                case .operation(let operation, _):
                    try validate(operation, in: documentPlan.document)
                case .fragment(let fragment, let includesSelectionSet, _):
                    guard includesSelectionSet else { continue }
                    try validateSelectionSet(
                        fragment.resolvedSelectionSet,
                        conformances: configuration.output.documents.fragments.conformances,
                        visibleNestedTypes: [:],
                        in: documentPlan.document.url
                    )
                }
            }
        }
    }

    private func validate(_ operation: ResolvedOperation, in document: Document) throws {
        if configuration.output.documents.accessLevel == .public, configuration.output.support.accessLevel == .internal {
            throw Codegen.Error(description: """
            Public operations expose AnyEncodable through 'extensions'. Set support.accessLevel to public.
            """)
        }
        var operationTypes = [
            SwiftTypeIdentifier.data: NestedTypeSource(
                description: "Generated operation response type: Data",
                responseKey: nil
            ),
        ]
        let variableDefinitions = operation.operation.ast.variableDefinitions ?? []
        if !variableDefinitions.isEmpty {
            operationTypes[.variables] = NestedTypeSource(
                description: "Generated operation variables type: Variables",
                responseKey: nil
            )
        }
        let decodesVariables = configuration.output.documents.operations.variables.conformances.contains {
            SwiftConformanceName(source: $0).includesDecodable
        }
        for variableDefinition in variableDefinitions {
            if decodesVariables, variableDefinition.type.typeName.usesNullableWrapper || variableDefinition.defaultValue != nil {
                throw Codegen.Error(description: """
                Variable '$\(variableDefinition.variable.name.value)' uses an encode-only nullable or default-value wrapper.
                Remove Decodable or replace Codable with Encodable in operations.variables.conformances.
                """)
            }
            if variableDefinition.variable.name.value == "extensions" {
                throw Codegen.Error(description: """
                \(document.url.path)
                $extensions conflicts with the operation initializer's 'extensions' parameter.
                Rename the variable and its references, for example to $inputExtensions.
                """)
            }
            try validateReferences(
                generatedTypeReferences(in: variableDefinition.type.typeName),
                shadowedBy: operationTypes,
                source: "Operation variable: \(variableDefinition.variable.name.value)",
                documentURL: document.url
            )
        }
        try validateSelectionSet(
            operation.resolvedSelectionSet,
            conformances: configuration.output.documents.operations.responseData.conformances,
            visibleNestedTypes: operationTypes,
            in: document.url
        )
    }

    private func validateSelectionSet(
        _ selectionSet: ResolvedSelectionSet,
        conformances: [String],
        visibleNestedTypes: [SwiftTypeIdentifier: NestedTypeSource],
        in documentURL: URL
    ) throws {
        let typePlan = SelectionSetTypePlan(selectionSet: selectionSet, conformances: conformances)
        let encodes = conformances.contains { SwiftConformanceName(source: $0).includesEncodable }
        if encodes, typePlan.hasFragments {
            throw Codegen.Error(description: """
            \(documentURL.path)
            Synthesized encoding would nest fragment properties under keys absent from the GraphQL response.
            Remove Encodable or replace Codable with Decodable on this response model.
            """)
        }
        var localTypes: [SwiftTypeIdentifier: NestedTypeSource] = [:]
        for declaration in typePlan.declarations {
            switch declaration.origin {
            case .codingKeys:
                if let conflictingSource = localTypes[declaration.name],
                   let responseKey = conflictingSource.responseKey {
                    throw responseKeyGeneratedTypeConflictError(
                        responseKey: responseKey,
                        typeName: declaration.name,
                        documentURL: documentURL
                    )
                }
                localTypes[declaration.name] = NestedTypeSource(
                    description: "Generated CodingKeys type",
                    responseKey: nil
                )
            case .responseKey(let responseKey):
                if let conflictingSource = localTypes[declaration.name],
                   let conflictingResponseKey = conflictingSource.responseKey {
                    throw conflictingFieldsError(
                        responseKey: responseKey,
                        conflictingResponseKey: conflictingResponseKey,
                        typeName: declaration.name,
                        documentURL: documentURL
                    )
                }
                localTypes[declaration.name] = NestedTypeSource(
                    description: "Response key: \(responseKey)",
                    responseKey: responseKey
                )
            }
        }
        let typesVisibleInScope = visibleNestedTypes.merging(localTypes) { _, local in local }
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, _):
                let references = generatedTypeReferences(in: field.type)
                if encodes, references.contains(Self.enumWrapper) {
                    throw Codegen.Error(description: """
                    Response field '\(responseKey)' uses GraphQLEnum, which only supports decoding.
                    Remove Encodable or replace Codable with Decodable on this response model.
                    """)
                }
                try validateReferences(
                    references,
                    shadowedBy: typesVisibleInScope,
                    source: "Response key: \(responseKey)",
                    documentURL: documentURL
                )
            case .fragmentSpread(let fragmentName, _):
                let typeName = SwiftTypeIdentifier(capitalizing: fragmentName)
                if let conflictingSource = typesVisibleInScope[typeName] {
                    if let responseKey = conflictingSource.responseKey {
                        throw fieldFragmentConflictError(
                            responseKey: responseKey,
                            fragmentName: fragmentName,
                            typeName: typeName,
                            documentURL: documentURL
                        )
                    }
                    throw generatedReferenceConflictError(
                        reference: typeName,
                        source: "Fragment: \(fragmentName)",
                        conflictingSource: conflictingSource,
                        documentURL: documentURL
                    )
                }
            }
        }
        for field in typePlan.fields {
            guard let nestedSelectionSet = field.type.unwrappedMap() else { continue }
            try validateSelectionSet(
                nestedSelectionSet,
                conformances: conformances,
                visibleNestedTypes: typesVisibleInScope,
                in: documentURL
            )
        }
    }

    private func validateReferences(
        _ references: Set<SwiftTypeIdentifier>,
        shadowedBy declarations: [SwiftTypeIdentifier: NestedTypeSource],
        source: String,
        documentURL: URL
    ) throws {
        for reference in references {
            if configuration.output.documents.accessLevel == .public,
               configuration.output.schema.accessLevel == .internal,
               schemaTypeNames.contains(reference) {
                throw Codegen.Error(description: """
                \(documentURL.path)
                Public documents expose internal schema type '\(reference.source)'. Set schema.accessLevel to public.
                """)
            }
            guard let conflictingSource = declarations[reference] else { continue }
            throw generatedReferenceConflictError(
                reference: reference,
                source: source,
                conflictingSource: conflictingSource,
                documentURL: documentURL
            )
        }
    }

    private func generatedTypeReferences(in type: ResolvedFieldType) -> Set<SwiftTypeIdentifier> {
        switch type {
        case .scalar(let typeName, let isEnum):
            let typeName = SwiftTypeIdentifier(swiftName: typeName)
            var references: Set<SwiftTypeIdentifier> = []
            if schemaTypeNames.contains(typeName) {
                references.insert(typeName)
            }
            if isEnum {
                references.insert(Self.enumWrapper)
            }
            return references
        case .map:
            return []
        case .list(let innerType), .optional(let innerType):
            return generatedTypeReferences(in: innerType)
        }
    }

    private func generatedTypeReferences(in type: SourceTypeName) -> Set<SwiftTypeIdentifier> {
        let name = SwiftTypeIdentifier(swiftName: type.namedType)
        return schemaTypeNames.contains(name) ? [name] : []
    }

    private func conflictingTopLevelDeclarationsError(
        _ declaration: GeneratedTypeDeclaration,
        conflictingDeclaration: GeneratedTypeDeclaration
    ) -> Codegen.Error {
        Codegen.Error(description: """
        Generated GraphQL definitions produce conflicting top-level Swift type names.
        Definitions:
        \(conflictingDeclaration.origin)
        \(declaration.origin)
        Swift type name: \(declaration.name.source)

        \(declaration.origin.resolution)
        """)
    }

    private func enumCaseNameConflictError(
        enumName: String,
        graphQLValue: String,
        conflictingGraphQLValue: String,
        caseName: String
    ) -> Codegen.Error {
        let coordinate = SchemaCoordinate.member(type: enumName, member: graphQLValue)
        let conflictingCoordinate = SchemaCoordinate.member(
            type: enumName,
            member: conflictingGraphQLValue
        )
        return Codegen.Error(description: """
        GraphQL enum values produce conflicting Swift case names after case conversion.
        Schema coordinates:
        \(conflictingCoordinate)
        \(coordinate)
        Swift case name: \(identifier(caseName))

        Change the enum case conversion or rename the GraphQL enum values so the generated case names are distinct.
        """)
    }

    private func conflictingFieldsError(
        responseKey: String,
        conflictingResponseKey: String,
        typeName: SwiftTypeIdentifier,
        documentURL: URL
    ) -> Codegen.Error {
        Codegen.Error(description: """
        GraphQL response keys produce conflicting Swift nested type names.
        Response keys:
        \(conflictingResponseKey)
        \(responseKey)
        Swift type name: \(typeName.source)
        File: \(documentURL)

        Use a GraphQL field alias to give one of these fields a response key that produces a distinct Swift type name.
        """)
    }

    private func fieldFragmentConflictError(
        responseKey: String,
        fragmentName: String,
        typeName: SwiftTypeIdentifier,
        documentURL: URL
    ) -> Codegen.Error {
        Codegen.Error(description: """
        A GraphQL response key and fragment name produce conflicting Swift type names.
        Response key: \(responseKey)
        Fragment: \(fragmentName)
        Swift type name: \(typeName.source)
        File: \(documentURL)

        Use a GraphQL field alias or rename the fragment so they produce distinct Swift type names.
        """)
    }

    private func generatedReferenceConflictError(
        reference: SwiftTypeIdentifier,
        source: String,
        conflictingSource: NestedTypeSource,
        documentURL: URL
    ) -> Codegen.Error {
        Codegen.Error(description: """
        A generated nested Swift type shadows a type referenced by generated code.
        \(conflictingSource.description)
        Reference source: \(source)
        Swift type name: \(reference.source)
        File: \(documentURL)

        Use a GraphQL field alias or rename the referenced GraphQL definition so the generated names are distinct.
        """)
    }

    private func responseKeyGeneratedTypeConflictError(
        responseKey: String,
        typeName: SwiftTypeIdentifier,
        documentURL: URL
    ) -> Codegen.Error {
        Codegen.Error(description: """
        A GraphQL response key conflicts with a generated Swift type name.
        Response key: \(responseKey)
        Swift type name: \(typeName.source)
        File: \(documentURL)

        Use a GraphQL field alias that does not shadow a generated Swift type.
        """)
    }
}
