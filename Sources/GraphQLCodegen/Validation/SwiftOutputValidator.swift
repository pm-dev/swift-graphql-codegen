import Foundation

struct SwiftOutputValidator {
    private struct NestedTypeSource {
        let description: String
        let responseKey: String?
    }

    private(set) var documentImports: Set<String> = []

    private let output: Configuration.Output
    private let documentPlans: [DocumentsWriter.DocumentPlan]
    private var types: SwiftTypeNames
    private let schemaTypeNames: Set<String>
    private let schemaTypePlans: [SchemaWriter.TypePlan]
    private let topLevelDeclarations: [GeneratedTypeDeclaration]
    private var shadowedFragments: Set<SwiftTypeIdentifier> = []
    private var reservedNames: Set<String>

    init(
        output: Configuration.Output,
        documentsWriter: DocumentsWriter,
        schemaWriter: SchemaWriter,
        supportWriter: SupportWriter,
    ) {
        self.output = output
        self.types = output.typeNames
        types.canUseSchema = output.documentsCanUseSchema
        self.documentPlans = documentsWriter.documentPlans
        self.schemaTypePlans = schemaWriter.typePlans
        let schemaDeclarations = schemaWriter.topLevelDeclarations
        self.schemaTypeNames = Set(schemaDeclarations.map(\.name.unescaped))
        self.topLevelDeclarations = supportWriter.topLevelDeclarations
            + documentsWriter.topLevelDeclarations
            + schemaDeclarations
        self.reservedNames = Set(topLevelDeclarations.map(\.name.unescaped))
    }

    mutating func validateDocuments() throws -> SwiftTypeNames {
        try validateTopLevelDeclarations()
        try validateSchemaTypes()
        try validateDocumentScopes()
        types.fragmentAliases = SwiftTypeNames.resolveFragmentAliases(for: shadowedFragments, reserving: reservedNames)
        return types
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
        }
        for (name, plan) in types.scalarPlans.sorted(by: { $0.key < $1.key }) {
            guard let root = plan.unqualifiedRoot, let declaration = declarationByTypeName[root] else { continue }
            if let target = plan.aliasTarget {
                guard plan.importedModule != nil, !target.contains("::") else { continue }
                throw scalarShadowingError(name, root: root, source: "Typealias: \(name) = \(target)")
            }
            // A bare mapping may intentionally name a support type or a fragment's nested type.
            if plan.importedModule == nil {
                if case .support = declaration.origin { continue }
                if root.unescaped != name { continue }
            }
            throw scalarShadowingError(name, root: root, source: declaration.origin.description)
        }
    }

    private func scalarShadowingError(_ name: String, root: SwiftTypeIdentifier, source: String) -> Codegen.Error {
        let module = output.schema.scalars.scalarMapping[name]?.module.map { " from '\($0.name)'" } ?? ""
        return Codegen.Error(description: """
        A generated type shadows '\(root.source)'\(module) in the mapping for scalar '\(name)'.
        \(source)

        Qualify the scalar mapping with a module and prefix: true, or use a module selector.
        """)
    }

    private func validateSchemaTypes() throws {
        for plan in schemaTypePlans {
            switch plan {
            case .enum(let type):
                try validateEnum(type)
            case .scalar(let scalar):
                let name = scalar.ast.name
                guard let alias = types.scalarPlans[name]?.aliasTarget else { continue }
                let target = alias.trimmingCharacters(in: .whitespacesAndNewlines)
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
                case .fragment(let fragment, let declaration):
                    try validateSelectionSet(
                        fragment.resolvedSelectionSet,
                        visibleNestedTypes: [:],
                        fragment: declaration.name,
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
        if !variableDefinitions.isEmpty {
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
            try validateReference(
                variableDefinition.type.typeName.namedType,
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
        _ selectionSet: ResolvedSelectionSet,
        visibleNestedTypes: [SwiftTypeIdentifier: NestedTypeSource],
        fragment: SwiftTypeIdentifier? = nil,
        in documentURL: URL,
    ) throws {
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
        for payload in selectionSet.responseCases {
            let name = SwiftTypeIdentifier(capitalizing: payload.typeName)
            localTypes[name] = NestedTypeSource(description: "Response case: \(payload.typeName)", responseKey: nil)
        }
        let typesVisibleInScope = visibleNestedTypes.merging(localTypes) { _, local in local }
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, _):
                // A property can hide the alias in a decoder call even when it declares no nested type.
                if responseKey.hasPrefix("__") { reservedNames.insert(responseKey) }
                guard case .scalar(let name, let isEnum) = field.type.leaf else { continue }
                let source = "Response key: \(responseKey)"
                if isEnum, let conflict = typesVisibleInScope[.graphQLEnum] {
                    throw generatedReferenceConflictError(
                        reference: .graphQLEnum,
                        source: source,
                        conflictingSource: conflict,
                        documentURL: documentURL,
                    )
                }
                try validateReference(
                    name,
                    shadowedBy: typesVisibleInScope,
                    fragment: fragment,
                    source: source,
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
        for nested in typePlan.nestedTypes {
            try validateSelectionSet(
                nested.selection,
                visibleNestedTypes: typesVisibleInScope,
                fragment: fragment,
                in: documentURL,
            )
        }
    }

    private mutating func validateReference(
        _ name: String,
        shadowedBy declarations: [SwiftTypeIdentifier: NestedTypeSource],
        fragment: SwiftTypeIdentifier? = nil,
        source: String,
        documentURL: URL,
    ) throws {
        let reference = SwiftTypeIdentifier(swiftName: name)
        let conflict = declarations[reference]
        if let scalar = types.directScalar(for: name, shadowed: conflict != nil) {
            if let module = scalar.importedModule { documentImports.insert(module) }
            guard let root = scalar.unqualifiedRoot else { return }
            if let conflict = declarations[root] {
                throw scalarShadowingError(
                    name,
                    root: root,
                    source: "\(conflict.description)\nReference source: \(source)\nFile: \(documentURL)",
                )
            }
            if let fragment { types.fragmentScalarRoots[fragment, default: []].insert(root.unescaped) }
            if root != reference { return }
        }
        guard schemaTypeNames.contains(name) else { return }
        if !types.canUseSchema {
            throw Codegen.Error(description: """
            \(documentURL.path)
            Public documents expose internal schema type '\(reference.source)'. Set schema.accessLevel to public.
            """)
        }
        if let conflict {
            throw generatedReferenceConflictError(
                reference: reference,
                source: source,
                conflictingSource: conflict,
                documentURL: documentURL,
            )
        }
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
