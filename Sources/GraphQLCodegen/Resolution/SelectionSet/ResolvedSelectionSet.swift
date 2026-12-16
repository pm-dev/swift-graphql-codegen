import OrderedCollections

typealias ResolvedSelectionSet = OrderedDictionary<String, ResolvedSelection>

/// Describes when a field or named fragment is selected relative to its enclosing object.
indirect enum SelectionCondition: Hashable, Sendable {
    case literal(Bool)
    case typename(String)
    case ancestorTypename(String, levelsUp: Int)
    case include(String)
    case skip(String)
    case and([SelectionCondition])
    case or([SelectionCondition])

    static func all(_ conditions: [SelectionCondition]) -> SelectionCondition? {
        let conditions = conditions.flatMap { condition in
            if case .and(let nested) = condition { return nested }
            return [condition]
        }
        if conditions.contains(.literal(false)) { return .literal(false) }
        let effectiveConditions = OrderedSet(conditions.filter { $0 != .literal(true) })
        switch effectiveConditions.count {
        case 0: return nil
        case 1: return effectiveConditions[0]
        default: return .and(effectiveConditions.elements)
        }
    }

    static func any(_ conditions: [SelectionCondition]) -> SelectionCondition? {
        let conditions = conditions.flatMap { condition in
            if case .or(let nested) = condition { return nested }
            return [condition]
        }
        if conditions.contains(.literal(true)) { return nil }
        let effectiveConditions = conditions.filter { $0 != .literal(false) }
        switch effectiveConditions.count {
        case 0: return .literal(false)
        case 1: return effectiveConditions[0]
        default: return .or(effectiveConditions)
        }
    }

    var inChildObject: Self {
        switch self {
        case .typename(let name): .ancestorTypename(name, levelsUp: 1)
        case .ancestorTypename(let name, let levelsUp): .ancestorTypename(name, levelsUp: levelsUp + 1)
        case .and(let conditions): .and(conditions.map(\.inChildObject))
        case .or(let conditions): .or(conditions.map(\.inChildObject))
        case .literal, .include, .skip: self
        }
    }

    var requiresCurrentTypename: Bool {
        switch self {
        case .typename: true
        case .literal, .ancestorTypename, .include, .skip: false
        case .and(let conditions), .or(let conditions): conditions.contains { $0.requiresCurrentTypename }
        }
    }

    var dependsOnDirectiveVariables: Bool {
        switch self {
        case .include, .skip: true
        case .literal, .typename, .ancestorTypename: false
        case .and(let conditions), .or(let conditions): conditions.contains { $0.dependsOnDirectiveVariables }
        }
    }

    var directiveVariableNames: Set<String> {
        switch self {
        case .include(let name), .skip(let name): [name]
        case .literal, .typename, .ancestorTypename: []
        case .and(let conditions), .or(let conditions):
            conditions.reduce(into: Set<String>()) { names, condition in
                names.formUnion(condition.directiveVariableNames)
            }
        }
    }

    func dependsOnAncestorTypename(levelsUp: Int? = nil) -> Bool {
        switch self {
        case .ancestorTypename(_, let conditionLevelsUp): levelsUp == nil || levelsUp == conditionLevelsUp
        case .literal, .typename, .include, .skip: false
        case .and(let conditions), .or(let conditions):
            conditions.contains { $0.dependsOnAncestorTypename(levelsUp: levelsUp) }
        }
    }
}

enum ResolvedSelection: Sendable {
    case fragmentSpread(String, condition: SelectionCondition?)
    case field(ResolvedField, condition: SelectionCondition?)

    private enum MergeError: Error {
        case incompatibleSelectionTypes(ResolvedSelection, ResolvedSelection)
    }

    var condition: SelectionCondition? {
        switch self {
        case .field(_, let condition), .fragmentSpread(_, let condition): condition
        }
    }

    func conditioned(by parent: SelectionCondition?) -> Self {
        guard let parent else { return self }
        return withCondition(SelectionCondition.all([parent, condition].compactMap { $0 }))
    }

    func withCondition(_ condition: SelectionCondition?) -> Self {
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

struct SelectionMergeConditions {
    let lhs: SelectionCondition?
    let rhs: SelectionCondition?

    var merged: SelectionCondition? {
        guard let lhs, let rhs else { return nil }
        return lhs == rhs ? lhs : SelectionCondition.any([lhs, rhs])
    }

    func merge(_ first: ResolvedSelectionSet, _ second: ResolvedSelectionSet) throws -> ResolvedSelectionSet {
        // Only differing branches can omit a child when the parent is present.
        guard lhs != rhs else {
            return try first.merging(second) { try $0.merging(with: $1) }
        }
        let left = lhs?.inChildObject
        let right = rhs?.inChildObject
        let parent = merged?.inChildObject
        var children = first.mapValues { $0.conditioned(by: left) }
        try children.merge(second.mapValues { $0.conditioned(by: right) }) { lhs, rhs in
            let child = try lhs.merging(with: rhs)
            // A separate fragment can contribute the parent even when all these directives are false.
            if case .fragmentSpread = child, child.condition?.dependsOnDirectiveVariables == true {
                return child
            }
            return child.condition == parent ? child.withCondition(nil) : child
        }
        return children
    }
}
