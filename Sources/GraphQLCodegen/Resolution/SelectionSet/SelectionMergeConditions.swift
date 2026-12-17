import OrderedCollections

struct SelectionMergeConditions {
    let lhs: SelectionCondition
    let rhs: SelectionCondition

    var merged: SelectionCondition {
        lhs == rhs ? lhs : .any([lhs, rhs])
    }

    func merge(_ first: ResolvedSelectionSet, _ second: ResolvedSelectionSet) throws -> ResolvedSelectionSet {
        // Only differing branches can omit a child when the parent is present.
        guard lhs != rhs else {
            return try first.merging(second) { try $0.merging(with: $1) }
        }
        let left = lhs.inChildObject
        let right = rhs.inChildObject
        let parent = merged.inChildObject
        var children = first.mapValues { $0.conditioned(by: left) }
        try children.merge(second.mapValues { $0.conditioned(by: right) }) { lhs, rhs in
            let child = try lhs.merging(with: rhs)
            // A separate fragment can contribute the parent even when all these directives are false.
            if case .fragmentSpread = child, child.condition.dependsOnDirectiveVariables {
                return child
            }
            return child.condition == parent ? child.withCondition(.always) : child
        }
        return children
    }
}
