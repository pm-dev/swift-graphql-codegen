enum ResolvedSelection: Sendable {
    case fragmentSpread(String, condition: SelectionCondition)
    case field(ResolvedField, condition: SelectionCondition)

    private enum MergeError: Error {
        case incompatibleSelectionTypes(ResolvedSelection, ResolvedSelection)
    }

    var condition: SelectionCondition {
        switch self {
        case .field(_, let condition), .fragmentSpread(_, let condition): condition
        }
    }

    func conditioned(by parent: SelectionCondition) -> Self {
        // A marker at the spread site already accounts for its entire enclosing path.
        guard parent != .always, condition.markerKeys.isEmpty else { return self }
        return withCondition(.all([parent, condition]))
    }

    func withCondition(_ condition: SelectionCondition) -> Self {
        switch self {
        case .field(let field, _): .field(field, condition: condition)
        case .fragmentSpread(let name, _): .fragmentSpread(name, condition: condition)
        }
    }

    func merging(with other: ResolvedSelection) throws -> ResolvedSelection {
        let conditions = SelectionMergeConditions(lhs: condition, rhs: other.condition)
        switch (self, other) {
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
