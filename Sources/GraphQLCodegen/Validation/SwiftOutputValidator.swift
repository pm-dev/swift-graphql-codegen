import Foundation

struct SwiftOutputValidator {
    private struct NestedTypeSource {
        let description: String
        let responseKey: String?
    }

    private let output: Configuration.Output
    private let documentPlans: [DocumentsWriter.DocumentPlan]
    private let schemaWriter: SchemaWriter
    private let topLevelDeclarations: [GeneratedTypeDeclaration]
    private let schemaTypeNames: Set<SwiftTypeIdentifier>
    private var shadowedFragments: Set<SwiftTypeIdentifier> = []
    private var reservedNames: Set<String>

    init(
        output: Configuration.Output,
        documentsWriter: DocumentsWriter,
        schemaWriter: SchemaWriter,
        supportWriter: SupportWriter,
    ) {
        self.output = output
        self.documentPlans = documentsWriter.documentPlans
        self.schemaWriter = schemaWriter
        self.topLevelDeclarations = supportWriter.topLevelDeclarations
            + documentsWriter.topLevelDeclarations
            + schemaWriter.topLevelDeclarations
        self.schemaTypeNames = Set(schemaWriter.topLevelDeclarations.map(\.name))
        self.reservedNames = Set(topLevelDeclarations.map(\.name.unescaped))
    }

    mutating func validateAndResolveFragmentAliases() throws -> [SwiftTypeIdentifier: String] {
        try validateTopLevelDeclarations()
        try validateSchemaTypes()
        try validateDocumentScopes()
        return SwiftTypeNames.resolveFragmentAliases(for: shadowedFragments, reserving: reservedNames)
    }

    private func validateTopLevelDeclarations() throws {
        var declarationByTypeName: [SwiftTypeIdentifier: GeneratedTypeDeclaration] = [:]
        for declaration in topLevelDeclarations {
            if let conflictingDeclaration = declarationByTypeName[declaration.name] {
                throw conflictingTopLevelDeclarationsError(
                    declaration,
                    conflictingDeclaration: conflictingDeclaration,
                )
            }
            declarationByTypeName[declaration.name] = declaration
            let name = declaration.name.unescaped
            guard output.typeNames.isUnqualifiedScalar(name) else { continue }
            // A bare mapping can intentionally name a generated support type such as JSONValue.
            if case .support = declaration.origin, output.schema.scalars.scalarMapping[name]?.module == nil { continue }
            throw scalarShadowingError(name, source: declaration.origin.description)
        }
    }

    private func scalarShadowingError(_ name: String, source: String) -> Codegen.Error {
        Codegen.Error(description: """
        A generated type shadows the unqualified mapping for scalar '\(name)'.
        \(source)

        For a standard library type, qualify the mapping with Swift, for example Swift.Double.
        Otherwise, rename the conflicting definition or use a different GraphQL field alias.
        Importing an external type with the same name still creates a conflicting typealias.
        """)
    }

    private func validateSchemaTypes() throws {
        for plan in schemaWriter.typePlans {
            switch plan {
            case .enum(let type):
                try validateEnum(type)
            case .scalar(let scalar):
                try validateScalarAlias(named: scalar.ast.name)
            case .inputObject(let input) where input.ast.isOneOf && input.ast.inputFields.isEmpty:
                throw Codegen.Error(description: """
                @oneOf input '\(input.ast.name)' has no fields to generate.
                Include deprecated fields or add a non-deprecated field to the schema.
                """)
            case .inputObject(let input):
                if !input.ast.isOneOf,
                   input.ast.inputFields.contains(where: { $0.name == SwiftTypeIdentifier.codingKeys.unescaped }),
                   requiresCodingKeys(output.schema.inputObjects.conformances) {
                    throw Codegen.Error(description: """
                    Input field '\(input.ast.name).CodingKeys' conflicts with Swift's synthesized CodingKeys.
                    Rename the field in the schema.
                    """)
                }
                if output.schema.accessLevel == .public, output.support.accessLevel == .internal {
                    try validatePublicInput(input)
                }
            }
        }
    }

    private func validateScalarAlias(named name: String) throws {
        guard let mapping = output.schema.scalars.scalarMapping[name] else { return }
        let unqualifiedType = mapping.typeName[...].withoutSwiftModulePrefix
        if let module = mapping.module, module.name == "Swift", module.prefix, unqualifiedType != mapping.typeName {
            throw Codegen.Error(description: """
            The mapping for scalar '\(name)' already qualifies '\(mapping.typeName)' with Swift.
            Use typeName: "\(unqualifiedType)" with prefix: true.
            """)
        }
        let target = mapping.aliasTarget(for: name).trimmingCharacters(in: .whitespacesAndNewlines)
        if target == name || target == "`\(name)`" {
            throw Codegen.Error(description: """
            Scalar '\(name)' generates a typealias that references itself.
            Set prefix: true on the mapping's module or use a different Swift type name.
            """)
        }
        guard !target.contains("::") else { return }
        let root = String(target.prefix { $0 != "." })
        guard reservedNames.contains(root) else { return }
        if let module = mapping.module?.name {
            let relativeType = target.trimmingPrefix(module + ".")
            throw Codegen.Error(description: """
            A generated type shadows '\(root)' from '\(module)' in the mapping for scalar '\(name)'.
            Use a type name relative to the module with prefix: true.
            .scalar(typeName: "\(relativeType)", module: .module(name: "\(module)", prefix: true))
            """)
        }
        // A dotted target can name a generated type such as Profile.Details.
        if root != target, root == "Swift" || schemaWriter.importedModules.contains(root) {
            throw Codegen.Error(description: """
            A generated type shadows module '\(root)' in the mapping for scalar '\(name)'.
            Use a module selector such as \(root)::\(target.dropFirst(root.count + 1)).
            """)
        }
    }

    private func requiresCodingKeys(_ conformances: [String]) -> Bool {
        conformances.includesEncodable || conformances.includesDecodable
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
                    caseName: caseName,
                )
            }
        }
    }

    private mutating func validateDocumentScopes() throws {
        for documentPlan in documentPlans {
            for definition in documentPlan.definitions {
                switch definition {
                case .operation(let operation, _):
                    try validate(operation, in: documentPlan.document)
                case .fragment(let fragment, _):
                    try validateSelectionSet(
                        fragment.resolvedSelectionSet,
                        visibleNestedTypes: [:],
                        in: documentPlan.document.url,
                    )
                }
            }
        }
    }

    private mutating func validate(_ operation: ResolvedOperation, in document: Document) throws {
        if output.documents.accessLevel == .public, output.support.accessLevel == .internal {
            throw Codegen.Error(description: """
            Public operations expose AnyEncodable through 'extensions'. Set support.accessLevel to public.
            """)
        }
        var operationTypes = [
            SwiftTypeIdentifier.data: NestedTypeSource(
                description: "Generated operation response type: Data",
                responseKey: nil,
            ),
        ]
        let variableDefinitions = operation.operation.ast.variableDefinitions ?? []
        if operation.hasVariables {
            operationTypes[.variables] = NestedTypeSource(
                description: "Generated operation variables type: Variables",
                responseKey: nil,
            )
        }
        for variableDefinition in variableDefinitions {
            if variableDefinition.variable.name.value == SwiftTypeIdentifier.codingKeys.unescaped,
               requiresCodingKeys(output.documents.operations.variables.conformances) {
                throw Codegen.Error(description: """
                \(document.url.path)
                $CodingKeys conflicts with Swift's synthesized CodingKeys. Rename the variable and its references.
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
                generatedTypeReferences(named: variableDefinition.type.typeName.namedType),
                shadowedBy: operationTypes,
                source: "Operation variable: \(variableDefinition.variable.name.value)",
                documentURL: document.url,
            )
        }
        try validateSelectionSet(
            operation.resolvedSelectionSet,
            visibleNestedTypes: operationTypes,
            in: document.url,
        )
    }

    private mutating func validateSelectionSet(
        _ selection: ResolvedSelectionSet,
        visibleNestedTypes: [SwiftTypeIdentifier: NestedTypeSource],
        payload: ResponseCase? = nil,
        in documentURL: URL,
    ) throws {
        // Only the enum's common fields and case types are visible across all payloads.
        let cases = payload == nil ? selection.responseCases : []
        let selectionSet = cases.isEmpty ? selection : selection.commonSelection
        let typePlan = SelectionSetTypePlan(selectionSet: selectionSet)
        var localTypes: [SwiftTypeIdentifier: NestedTypeSource] = [:]
        for nested in typePlan.nestedTypes {
            if let conflictingKey = localTypes[nested.name]?.responseKey {
                throw conflictingFieldsError(
                    responseKey: nested.responseKey,
                    conflictingResponseKey: conflictingKey,
                    typeName: nested.name,
                    documentURL: documentURL,
                )
            }
            localTypes[nested.name] = NestedTypeSource(
                description: "Response key: \(nested.responseKey)",
                responseKey: nested.responseKey,
            )
        }
        // Both a nested type and a property named CodingKeys interfere with Codable synthesis.
        let codingKeys = SwiftTypeIdentifier.codingKeys
        let key = localTypes[codingKeys]?.responseKey ?? codingKeys.unescaped
        if selectionSet[key] != nil {
            throw responseKeyGeneratedTypeConflictError(
                responseKey: key,
                typeName: codingKeys,
                documentURL: documentURL,
            )
        }
        localTypes[codingKeys] = NestedTypeSource(description: "Generated CodingKeys type", responseKey: nil)
        for responseCase in cases {
            let name = SwiftTypeIdentifier(capitalizing: responseCase.typeName)
            localTypes[name] = NestedTypeSource(description: "Response case: \(responseCase.typeName)", responseKey: nil)
        }
        let typesVisibleInScope = visibleNestedTypes.merging(localTypes) { _, local in local }
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, _):
                // A property can hide the alias in a decoder call even when it declares no nested type.
                if responseKey.hasPrefix("__") { reservedNames.insert(responseKey) }
                try validateReferences(
                    generatedTypeReferences(in: field.type),
                    shadowedBy: typesVisibleInScope,
                    source: "Response key: \(responseKey)",
                    documentURL: documentURL,
                )
            case .membership: break
            case .fragmentSpread(let fragmentName, _):
                let typeName = SwiftTypeIdentifier(capitalizing: fragmentName)
                if typesVisibleInScope[typeName] != nil {
                    shadowedFragments.insert(typeName)
                }
            }
        }
        for responseCase in cases {
            try validateSelectionSet(
                responseCase.selection,
                visibleNestedTypes: typesVisibleInScope,
                payload: responseCase,
                in: documentURL,
            )
        }
        for nested in typePlan.nestedTypes {
            // Payloads reference shared nested types through aliases declared on the payload.
            if let payload, !payload.specializedFields.contains(nested.responseKey) { continue }
            try validateSelectionSet(
                nested.selection,
                visibleNestedTypes: typesVisibleInScope,
                in: documentURL,
            )
        }
    }

    private func validateReferences(
        _ references: Set<SwiftTypeIdentifier>,
        shadowedBy declarations: [SwiftTypeIdentifier: NestedTypeSource],
        source: String,
        documentURL: URL,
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
            if output.typeNames.isUnqualifiedScalar(reference.unescaped) {
                throw scalarShadowingError(
                    reference.unescaped,
                    source: "\(conflictingSource.description)\nReference source: \(source)\nFile: \(documentURL)",
                )
            }
            throw generatedReferenceConflictError(
                reference: reference,
                source: source,
                conflictingSource: conflictingSource,
                documentURL: documentURL,
            )
        }
    }

    private func generatedTypeReferences(in type: ResolvedFieldType) -> Set<SwiftTypeIdentifier> {
        switch type {
        case .scalar(let typeName, let isEnum):
            var references = generatedTypeReferences(named: typeName)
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

    private func generatedTypeReferences(named name: String) -> Set<SwiftTypeIdentifier> {
        let reference = SwiftTypeIdentifier(swiftName: name)
        return schemaTypeNames.contains(reference) || output.typeNames.isUnqualifiedScalar(name) ? [reference] : []
    }

    private func conflictingTopLevelDeclarationsError(
        _ declaration: GeneratedTypeDeclaration,
        conflictingDeclaration: GeneratedTypeDeclaration,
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
        caseName: String,
    ) -> Codegen.Error {
        let coordinate = SchemaCoordinate.member(type: enumName, member: graphQLValue)
        let conflictingCoordinate = SchemaCoordinate.member(
            type: enumName,
            member: conflictingGraphQLValue,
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
        documentURL: URL,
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
        conflictingSource: NestedTypeSource,
        documentURL: URL,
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
        documentURL: URL,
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
