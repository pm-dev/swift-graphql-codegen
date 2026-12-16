import OrderedCollections

struct ResolvedField {
    private enum MergeError: Error {
        case incompatibleFields(ResolvedField, ResolvedField)
    }

    let type: ResolvedFieldType
    let deprecation: Deprecation?
    let description: String?

    func merging(
        with other: ResolvedField,
        conditions: SelectionMergeConditions
    ) throws -> ResolvedField {
        guard deprecation == other.deprecation
        else {
            throw MergeError.incompatibleFields(self, other)
        }
        var descriptions = OrderedSet<String>()
        if let description {
            descriptions.append(description)
        }
        if let otherDescription = other.description {
            descriptions.append(otherDescription)
        }
        return try ResolvedField(
            type: type.merging(with: other.type, conditions: conditions),
            deprecation: deprecation,
            description: descriptions.joined(separator: "\n")
        )
    }

    func asOptional() -> ResolvedField {
        switch type {
        case .optional:
            self
        case .list, .map, .scalar:
            ResolvedField(
                type: .optional(innerType: type),
                deprecation: deprecation,
                description: description
            )
        }
    }

    func asNonOptional() -> ResolvedField {
        switch type {
        case .optional(let innerType):
            ResolvedField(
                type: innerType,
                deprecation: deprecation,
                description: description
            )
        case .list, .map, .scalar:
            self
        }
    }

    func sourceTypeName(responseKey: String, scalars: SwiftScalarNames) -> SourceTypeName {
        type.sourceTypeName(responseKey: responseKey, scalars: scalars)
    }
}

extension ResolvedFieldType {
    fileprivate func sourceTypeName(responseKey: String, scalars: SwiftScalarNames) -> SourceTypeName {
        switch self {
        case .scalar(let name, let isEnum):
            let typeName = SwiftTypeIdentifier(swiftName: name).source
            if isEnum { return .name("GraphQLEnum<\(typeName)>") }
            return .name(scalars.nativeType(for: name) ?? typeName)
        case .map: return .name(SwiftTypeIdentifier(capitalizing: responseKey).source)
        case .list(let inner): return .list(inner.sourceTypeName(responseKey: responseKey, scalars: scalars))
        case .optional(let inner): return .optional(inner.sourceTypeName(responseKey: responseKey, scalars: scalars))
        }
    }
}
