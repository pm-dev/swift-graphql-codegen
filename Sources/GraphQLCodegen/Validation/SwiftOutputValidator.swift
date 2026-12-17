import Foundation

struct SwiftOutputValidator {
    private let outputPlan: CodegenOutputPlan
    private let schemaTypeNames: Set<SwiftTypeIdentifier>

    private var output: Configuration.Output {
        outputPlan.configuration.output
    }

    init(outputPlan: CodegenOutputPlan) {
        self.outputPlan = outputPlan
        self.schemaTypeNames = Set(outputPlan.schemaWriter.topLevelDeclarations.map(\.name))
    }

    func validate(scopes: [SelectionSetScope]) throws {
        try validateTopLevelDeclarations()
        try validateSchemaTypes()
        for scope in scopes {
            if let operation = scope.rootOperation {
                try validate(operation, in: scope.documentURL)
            }
            try validate(scope)
        }
    }

    private func validateTopLevelDeclarations() throws {
        var declarationByTypeName: [SwiftTypeIdentifier: GeneratedTypeDeclaration] = [:]
        for declaration in outputPlan.topLevelDeclarations {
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
                if output.schema.accessLevel == .public, output.support.accessLevel == .internal {
                    try validatePublicInput(input)
                }
            }
        }
    }

    private func validatePublicInput(_ input: Schema.InputObject) throws {
        for field in input.ast.inputFields {
            let type = field.type.typeName
            let usesSupport = input.ast.isOneOf
                ? type.required.usesNullableWrapper
                : type.usesNullableWrapper || field.defaultValue != nil
            if usesSupport {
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

        let conversion = output.schema.enums.caseConversion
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
            if caseName == "allCases", SchemaEnumBuilder(enum: type).requiresExplicitAllCases(in: output) {
                throw Codegen.Error(description: """
                GraphQL value '\(name).\(value.name)' conflicts with the generated 'allCases' property.
                Enums with deprecated cases require an explicit implementation of 'allCases'.
                Remove CaseIterable from output.schema.enums.conformances.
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

    private func validate(_ operation: ResolvedOperation, in documentURL: URL) throws {
        if output.documents.accessLevel == .public, output.support.accessLevel == .internal {
            throw Codegen.Error(description: """
            Public operations expose AnyEncodable through 'extensions'. Set support.accessLevel to public.
            """)
        }
        let operationTypes = operation.nestedTypes
        let variableDefinitions = operation.operation.ast.variableDefinitions ?? []
        for variableDefinition in variableDefinitions {
            if variableDefinition.variable.name.value == "extensions" {
                throw Codegen.Error(description: """
                \(documentURL.path)
                $extensions conflicts with the operation initializer's 'extensions' parameter.
                Rename the variable and its references, for example to $inputExtensions.
                """)
            }
            try validateReferences(
                generatedTypeReferences(in: variableDefinition.type.typeName),
                shadowedBy: operationTypes,
                source: "Operation variable: \(variableDefinition.variable.name.value)",
                documentURL: documentURL
            )
        }
    }

    private func validate(_ scope: SelectionSetScope) throws {
        var responseKeys: [SwiftTypeIdentifier: String] = [:]
        for declaration in scope.declarations {
            if let key = responseKeys[declaration.name] {
                switch declaration.origin {
                case .codingKeys:
                    throw responseKeyGeneratedTypeConflictError(
                        responseKey: key,
                        typeName: declaration.name,
                        documentURL: scope.documentURL
                    )
                case .responseKey(let responseKey):
                    throw conflictingFieldsError(
                        responseKey: responseKey,
                        conflictingResponseKey: key,
                        typeName: declaration.name,
                        documentURL: scope.documentURL
                    )
                }
            }
            if case .responseKey(let key) = declaration.origin {
                responseKeys[declaration.name] = key
            }
        }
        for (responseKey, selection) in scope.selectionSet {
            switch selection {
            case .field(let field, _):
                try validateReferences(
                    generatedTypeReferences(in: field.type),
                    shadowedBy: scope.visibleTypes,
                    source: "Response key: \(responseKey)",
                    documentURL: scope.documentURL
                )
            case .fragmentSpread(let fragmentName, _):
                if scope.conformances.contains(where: { SwiftConformanceName(source: $0).includesEncodable }) {
                    throw Codegen.Error(description: """
                    \(scope.documentURL.path)
                    Synthesized encoding would nest the fields of '...\(fragmentName)' under an extra key.
                    Remove Encodable or replace Codable with Decodable on this response model.
                    """)
                }
            }
        }
    }

    private func validateReferences(
        _ references: Set<SwiftTypeIdentifier>,
        shadowedBy declarations: [SwiftTypeIdentifier: String],
        source: String,
        documentURL: URL
    ) throws {
        for reference in references {
            if output.documents.accessLevel == .public,
               output.schema.accessLevel == .internal,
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
                references.insert(SwiftTypeIdentifier(swiftName: "GraphQLEnum"))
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

    private func generatedReferenceConflictError(
        reference: SwiftTypeIdentifier,
        source: String,
        conflictingSource: String,
        documentURL: URL
    ) -> Codegen.Error {
        Codegen.Error(description: """
        A generated nested Swift type shadows a type referenced by generated code.
        \(conflictingSource)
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
