import OrderedCollections

struct ResolvedField {
    let type: ResolvedFieldType
    let coordinatesByDeprecationReason: [String: Set<String>]
    let description: String?

    var deprecation: Deprecation? {
        guard let reason = coordinatesByDeprecationReason.keys.first else { return nil }
        guard coordinatesByDeprecationReason.count > 1 else { return Deprecation(reason: reason) }

        var message = ""
        for (reason, coordinates) in coordinatesByDeprecationReason.sorted(by: { $0.key < $1.key }) {
            if let last = message.last {
                message += last.isPunctuation ? " " : ". "
            }
            message += "\(coordinates.sorted().joined(separator: ", ")): \(reason)"
        }
        return Deprecation(reason: message)
    }

    func merging(
        with other: ResolvedField,
        conditions: SelectionMergeConditions
    ) throws -> ResolvedField {
        // A merged property is deprecated only if every selection is deprecated.
        let mergedReasons = coordinatesByDeprecationReason.isEmpty || other.coordinatesByDeprecationReason.isEmpty
            ? [:]
            : coordinatesByDeprecationReason.merging(other.coordinatesByDeprecationReason) { $0.union($1) }
        var descriptions = OrderedSet<String>()
        if let description {
            descriptions.append(description)
        }
        if let otherDescription = other.description {
            descriptions.append(otherDescription)
        }
        return try ResolvedField(
            type: type.merging(with: other.type, conditions: conditions),
            coordinatesByDeprecationReason: mergedReasons,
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
                coordinatesByDeprecationReason: coordinatesByDeprecationReason,
                description: description
            )
        }
    }

    func asNonOptional() -> ResolvedField {
        switch type {
        case .optional(let innerType):
            ResolvedField(
                type: innerType,
                coordinatesByDeprecationReason: coordinatesByDeprecationReason,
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
