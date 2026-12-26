import OrderedCollections

struct FieldResolver {
    let fieldSelection: GraphQLAST.Field
    let fieldSchema: __Schema.__Field
    let schema: Schema
    let schemaCoordinate: SchemaCoordinate
    let documents: Documents
    let markers: FragmentMarkers
    let hasAbstractAncestor: Bool
    let fragmentDirectives: SelectionCondition

    func resolve() throws -> ResolvedField {
        try ResolvedField(
            type: resolveFieldType(schema.fieldType(fieldSchema)),
            coordinatesByDeprecationReason: fieldSchema.deprecation.map {
                [$0.reason: [schemaCoordinate.description]]
            } ?? [:],
            description: fieldSchema.description,
        )
    }

    private func resolveFieldType(
        _ fieldType: Schema.Field,
    ) throws -> ResolvedFieldType {
        switch fieldType {
        case .nullable(let value): try .optional(innerType: resolveFieldValue(value))
        case .nonNull(let value): try resolveFieldValue(value)
        }
    }

    private func resolveFieldValue(
        _ value: Schema.Field.Value,
    ) throws -> ResolvedFieldType {
        switch value {
        case .SCALAR(let scalarType):
            return .scalar(typeName: scalarType.ast.name, isEnum: false)
        case .OBJECT(let objectType):
            return try resolveSelectionSet(on: .OBJECT(objectType))
        case .INTERFACE(let interfaceType):
            return try resolveSelectionSet(on: .INTERFACE(interfaceType))
        case .UNION(let unionType):
            return try resolveSelectionSet(on: .UNION(unionType))
        case .ENUM(let `enum`):
            return .scalar(typeName: `enum`.ast.name, isEnum: true)
        case .LIST(let innerType):
            return try .list(innerType: resolveFieldType(innerType))
        }
    }

    private func resolveSelectionSet(on type: Schema.SelectionSet) throws -> ResolvedFieldType {
        guard let selectionSet = fieldSelection.selectionSet else {
            throw missingSelectionSetError()
        }
        return try .map(
            SelectionSetResolver(
                onType: type,
                selectionSet: selectionSet,
                schema: schema,
                documents: documents,
                markers: markers,
                hasAbstractAncestor: hasAbstractAncestor,
                inheritedDirectives: fragmentDirectives,
            ).resolve(),
        )
    }

    private func missingSelectionSetError() -> Codegen.Error {
        Codegen.Error(description: "Selected field \(schemaCoordinate), which requires a selection set.")
    }
}
