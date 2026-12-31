indirect enum ResolvedFieldType: Sendable {
    case scalar(typeName: String, isEnum: Bool)
    case map(ResolvedSelectionSet)
    case list(innerType: ResolvedFieldType)
    case optional(innerType: ResolvedFieldType)

    private enum MergeError: Error {
        case incompatibleFieldTypes(ResolvedFieldType, ResolvedFieldType)
    }

    var isOptional: Bool {
        if case .optional = self { return true }
        return false
    }

    func optional(if needed: Bool) -> Self {
        needed && !isOptional ? .optional(innerType: self) : self
    }

    func merging(
        with other: ResolvedFieldType,
        conditions: SelectionMergeConditions,
    ) throws -> ResolvedFieldType {
        switch (self, other) {
        case (.scalar(let name1, let isEnum1), .scalar(let name2, let isEnum2)):
            guard name1 == name2, isEnum1 == isEnum2 else {
                throw MergeError.incompatibleFieldTypes(self, other)
            }
            return self
        case (.map(let selectionSet1), .map(let selectionSet2)):
            return try .map(conditions.merge(selectionSet1, selectionSet2))
        case (.optional(let inner1), .optional(let inner2)):
            return try .optional(innerType: inner1.merging(with: inner2, conditions: conditions))
        case (.list(let inner1), .list(let inner2)):
            return try .list(innerType: inner1.merging(with: inner2, conditions: conditions))
        default: throw MergeError.incompatibleFieldTypes(self, other)
        }
    }
}

extension ResolvedFieldType {
    enum Leaf {
        case scalar(String, isEnum: Bool)
        case map(ResolvedSelectionSet)
    }

    var leaf: Leaf {
        switch self {
        case .scalar(let name, let isEnum): .scalar(name, isEnum: isEnum)
        case .map(let nested): .map(nested)
        case .list(let inner), .optional(let inner): inner.leaf
        }
    }

    func mappingSelectionSets(_ transform: (ResolvedSelectionSet) throws -> ResolvedSelectionSet) rethrows -> Self {
        switch self {
        case .scalar: self
        case .map(let fields): try .map(transform(fields))
        case .optional(let inner): try .optional(innerType: inner.mappingSelectionSets(transform))
        case .list(let inner): try .list(innerType: inner.mappingSelectionSets(transform))
        }
    }

    func unwrappedMap() -> ResolvedSelectionSet? {
        guard case .map(let nested) = leaf else { return nil }
        return nested
    }
}
