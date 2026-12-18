enum ResolvedSelection: Sendable {
    case fragmentSpread(String, condition: SelectionCondition)
    /// A conditional spread inside a named projection can differ from the
    /// combined spread on the enclosing model.
    case membership(String, condition: SelectionCondition)
    case field(ResolvedField, condition: SelectionCondition)

    private enum MergeError: Error {
        case incompatibleSelectionTypes(ResolvedSelection, ResolvedSelection)
    }

    var condition: SelectionCondition {
        switch self {
        case .field(_, let condition), .membership(_, let condition), .fragmentSpread(_, let condition): condition
        }
    }

    func conditioned(by parent: SelectionCondition) -> Self {
        guard parent != .always else { return self }
        return withCondition(condition.conditioned(by: parent))
    }

    func withCondition(_ condition: SelectionCondition) -> Self {
        switch self {
        case .membership(let key, _): .membership(key, condition: condition)
        case .field(let field, _): .field(field, condition: condition)
        case .fragmentSpread(let name, _): .fragmentSpread(name, condition: condition)
        }
    }

    func merging(with other: ResolvedSelection) throws -> ResolvedSelection {
        let conditions = SelectionMergeConditions(lhs: condition, rhs: other.condition)
        switch (self, other) {
        case (.membership(let key, _), .membership): return .membership(key, condition: conditions.merged)
        case (.fragmentSpread(let name, _), .fragmentSpread):
            return .fragmentSpread(name, condition: conditions.merged)
        case (.field(let field, _), .field(let otherField, _)):
            let merged = try field.merging(with: otherField, conditions: conditions)
            return .field(merged, condition: conditions.merged)
        default:
            throw MergeError.incompatibleSelectionTypes(self, other)
        }
    }
}
