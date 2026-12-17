import OrderedCollections

/// Describes when a field or named fragment is selected relative to its enclosing object.
indirect enum SelectionCondition: Hashable, Sendable {
    case always
    case never
    case typename(String)
    case marker(String)
    case ancestorTypename(String, levelsUp: Int)
    case include(String)
    case skip(String)
    case and([SelectionCondition])
    case or([SelectionCondition])

    static func all(_ conditions: [SelectionCondition]) -> SelectionCondition {
        var effectiveConditions = OrderedSet<SelectionCondition>()
        for condition in conditions {
            switch condition {
            case .always: continue
            case .never: return .never
            case .and(let nested): effectiveConditions.append(contentsOf: nested)
            default: effectiveConditions.append(condition)
            }
        }
        switch effectiveConditions.count {
        case 0: return .always
        case 1: return effectiveConditions[0]
        default: return .and(effectiveConditions.elements)
        }
    }

    static func any(_ conditions: [SelectionCondition]) -> SelectionCondition {
        var effectiveConditions = [SelectionCondition]()
        for condition in conditions {
            switch condition {
            case .never: continue
            case .always: return .always
            case .or(let nested): effectiveConditions.append(contentsOf: nested)
            default: effectiveConditions.append(condition)
            }
        }
        switch effectiveConditions.count {
        case 0: return .never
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
        case .always, .never, .marker, .include, .skip: self
        }
    }

    var markerKeys: [String] {
        switch self {
        case .marker(let key): [key]
        case .and(let conditions), .or(let conditions): conditions.flatMap(\.markerKeys)
        default: []
        }
    }

    var requiresCurrentTypename: Bool {
        switch self {
        case .typename: true
        case .always, .never, .marker, .ancestorTypename, .include, .skip: false
        case .and(let conditions), .or(let conditions): conditions.contains { $0.requiresCurrentTypename }
        }
    }

    var dependsOnDirectiveVariables: Bool {
        switch self {
        case .include, .skip: true
        case .always, .never, .marker, .typename, .ancestorTypename: false
        case .and(let conditions), .or(let conditions): conditions.contains { $0.dependsOnDirectiveVariables }
        }
    }

    var directiveVariableNames: Set<String> {
        switch self {
        case .include(let name), .skip(let name): [name]
        case .always, .never, .marker, .typename, .ancestorTypename: []
        case .and(let conditions), .or(let conditions):
            conditions.reduce(into: Set<String>()) { names, condition in
                names.formUnion(condition.directiveVariableNames)
            }
        }
    }

    func conditioned(by parent: Self) -> Self {
        guard !markerKeys.isEmpty else { return .all([parent, self]) }
        // A marker covers only its own spread path. Other alternatives still need the parent.
        if case .or(let conditions) = self {
            return .any(conditions.map { $0.conditioned(by: parent) })
        }
        return self
    }

    func dependsOnAncestorTypename(levelsUp: Int? = nil) -> Bool {
        switch self {
        case .ancestorTypename(_, let conditionLevelsUp): levelsUp == nil || levelsUp == conditionLevelsUp
        case .always, .never, .marker, .typename, .include, .skip: false
        case .and(let conditions), .or(let conditions):
            conditions.contains { $0.dependsOnAncestorTypename(levelsUp: levelsUp) }
        }
    }
}
