import OrderedCollections

struct ResolvedField {
    let type: ResolvedFieldType
    let deprecation: Deprecation?
    let description: String?

    func merging(
        with other: ResolvedField,
        conditions: SelectionMergeConditions
    ) throws -> ResolvedField {
        // A merged property is deprecated only if every selection is deprecated.
        let mergedDeprecation: Deprecation?
        if let deprecation, let otherDeprecation = other.deprecation {
            mergedDeprecation = deprecation == otherDeprecation
                ? deprecation
                : Deprecation(reason: "Deprecated on all selected types.")
        } else {
            mergedDeprecation = nil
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
            deprecation: mergedDeprecation,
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

    func sourceTypeName(responseKey: String, types: SwiftTypeNames) -> SourceTypeName {
        type.sourceTypeName(responseKey: responseKey, types: types)
    }
}

extension ResolvedFieldType {
    fileprivate func sourceTypeName(responseKey: String, types: SwiftTypeNames) -> SourceTypeName {
        switch self {
        case .scalar(let name, let isEnum):
            let typeName = SwiftTypeIdentifier(swiftName: name).source
            if isEnum { return .name("GraphQLEnum<\(typeName)>") }
            return .name(types.nativeType(for: name) ?? typeName)
        case .map: return .name(SwiftTypeIdentifier(capitalizing: responseKey).source)
        case .list(let inner): return .list(inner.sourceTypeName(responseKey: responseKey, types: types))
        case .optional(let inner): return .optional(inner.sourceTypeName(responseKey: responseKey, types: types))
        }
    }
}
