import OrderedCollections

struct ResolvedField {
    /// Only a discriminator carries the concrete types distinguished by this selection.
    var refinements: OrderedDictionary<String, SelectionCondition> = [:]
    var responseCases: [ResponseCase] = []

    var isMasked = false
    var projectedBy: Set<String> = []
    var type: ResolvedFieldType
    let coordinatesByDeprecationReason: OrderedDictionary<String, OrderedSet<String>>
    let description: String?

    var deprecation: Deprecation? {
        guard let reason = coordinatesByDeprecationReason.keys.first else { return nil }
        guard coordinatesByDeprecationReason.count > 1 else { return Deprecation(reason: reason) }

        var message = ""
        for (reason, coordinates) in coordinatesByDeprecationReason {
            if let last = message.last {
                message += last.isPunctuation ? " " : ". "
            }
            message += "\(coordinates.joined(separator: ", ")): \(reason)"
        }
        return Deprecation(reason: message)
    }

    func merging(
        with other: ResolvedField,
        conditions: SelectionMergeConditions,
    ) throws -> ResolvedField {
        // A merged property is deprecated only if every selection is deprecated.
        let bothDeprecated = !coordinatesByDeprecationReason.isEmpty && !other.coordinatesByDeprecationReason.isEmpty
        let mergedReasons = bothDeprecated
            ? coordinatesByDeprecationReason.merging(other.coordinatesByDeprecationReason) { $0.union($1) }
            : [:]
        var descriptions = OrderedSet<String>()
        if let description {
            descriptions.append(description)
        }
        if let otherDescription = other.description {
            descriptions.append(otherDescription)
        }
        return try ResolvedField(
            refinements: refinements.merging(other.refinements) { .any([$0, $1]) },
            projectedBy: projectedBy.union(other.projectedBy),
            type: type.merging(with: other.type, conditions: conditions),
            coordinatesByDeprecationReason: mergedReasons,
            description: descriptions.joined(separator: "\n"),
        )
    }
}

extension ResolvedFieldType {
    func sourceTypeName(responseKey: String, types: SwiftTypeNames) -> SourceTypeName {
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
