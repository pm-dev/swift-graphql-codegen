import OrderedCollections

struct ResolvedField: Hashable {
    // swiftformat:disable:next spaceAroundOperators
    static func == (lhs: Self, rhs: Self) -> Bool {
        // Swift strings compare canonically equivalent Unicode as equal. Reusing a
        // model must also preserve the exact spelling of its generated comments.
        guard lhs.refinements == rhs.refinements,
              lhs.responseCases == rhs.responseCases,
              lhs.coordinatesByDeprecationReason == rhs.coordinatesByDeprecationReason,
              lhs.type == rhs.type else { return false }
        if let left = lhs.description, let right = rhs.description {
            return left.utf8.elementsEqual(right.utf8)
        }
        return lhs.description == rhs.description
    }

    /// Only a discriminator carries the concrete types distinguished by this selection.
    var refinements: OrderedDictionary<String, SelectionCondition> = [:]
    var responseCases: [ResponseCase] = []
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
            refinements: refinements.merging(other.refinements) { .any([$0, $1]) },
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

    func sourceTypeName(responseKey: String, types: SwiftTypeNames) -> SourceTypeName {
        type.sourceTypeName(responseKey: responseKey, types: types)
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
