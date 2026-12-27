enum ResolvedSelection: Sendable {
    case fragmentSpread(String, condition: SelectionCondition)
    /// A projection can select a field or spread independently of the merged model.
    /// For a field, keep the response key so its availability can replace the flag.
    case membership(field: String?, condition: SelectionCondition)
    case field(ResolvedField, condition: SelectionCondition)

    private enum MergeError: Error {
        case incompatibleSelectionTypes(ResolvedSelection, ResolvedSelection)
    }

    var condition: SelectionCondition {
        switch self {
        case .field(_, let condition), .membership(_, let condition), .fragmentSpread(_, let condition): condition
        }
    }

    /// A shared field can become unconditional while its children still depend on this object's marker.
    /// Pass nil for levelsUp to collect markers across the entire definition.
    func markerKeys(for typename: String? = nil, levelsUp: Int? = 0) -> [String] {
        var keys = condition.markerKeys(for: typename, levelsUp: levelsUp)
        if case .field(let field, _) = self, let child = field.type.unwrappedMap() {
            for selection in child.values {
                keys += selection.markerKeys(for: typename, levelsUp: levelsUp.map { $0 + 1 })
            }
        }
        return keys
    }

    func conditioned(by parent: SelectionCondition) -> Self {
        guard parent != .always else { return self }
        // A known child type can resolve a marker statically. Its parent spread must still be selected.
        let combined = SelectionCondition.all([parent, condition])
        guard case .field(var field, _) = self else { return withCondition(combined) }
        if combined == .never {
            // Dropping the discriminator also invalidates descendant checks on its type.
            field.refinements = [:]
            field.type = field.type.mappingSelectionSets { $0.mapValues { $0.conditioned(by: .never) } }
        } else if !field.refinements.isEmpty {
            // A sibling can select __typename without selecting the same concrete cases.
            field.refinements = field.refinements.mapValues { .all([parent, $0]) }
        }
        return .field(field, condition: combined)
    }

    func withCondition(_ condition: SelectionCondition) -> Self {
        switch self {
        case .membership(let key, _): .membership(field: key, condition: condition)
        case .field(let field, _): .field(field, condition: condition)
        case .fragmentSpread(let name, _): .fragmentSpread(name, condition: condition)
        }
    }

    func merging(with other: ResolvedSelection) throws -> ResolvedSelection {
        let conditions = SelectionMergeConditions(lhs: condition, rhs: other.condition)
        switch (self, other) {
        case (.membership(let key, _), .membership): return .membership(field: key, condition: conditions.merged)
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
