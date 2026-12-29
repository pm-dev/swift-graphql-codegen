import OrderedCollections

/// Describes when a field or named fragment is selected relative to its enclosing object.
indirect enum SelectionCondition: Hashable, Sendable {
    case always
    case never
    case typename(String, levelsUp: Int = 0)
    /// Known payloads can resolve local type conditions statically. Other payloads
    /// use the server marker, including for future implementations.
    case marker(String, matching: Set<String>, levelsUp: Int = 0)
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
        var effectiveConditions = OrderedSet<SelectionCondition>()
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
        default: return .or(effectiveConditions.elements)
        }
    }

    var inChildObject: Self {
        switch self {
        case .typename(let name, let depth): .typename(name, levelsUp: depth + 1)
        case .and(let conditions): .and(conditions.map(\.inChildObject))
        case .or(let conditions): .or(conditions.map(\.inChildObject))
        case .marker(let key, let types, let depth): .marker(key, matching: types, levelsUp: depth + 1)
        case .always, .never, .include, .skip: self
        }
    }

    var requiresCurrentTypename: Bool {
        switch self {
        case .typename(_, 0): true
        case .always, .never, .marker, .typename, .include, .skip: false
        case .and(let conditions), .or(let conditions): conditions.contains { $0.requiresCurrentTypename }
        }
    }

    var directiveVariableNames: Set<String> {
        switch self {
        case .include(let name), .skip(let name): [name]
        case .always, .never, .marker, .typename: []
        case .and(let conditions), .or(let conditions):
            conditions.reduce(into: Set<String>()) { names, condition in
                names.formUnion(condition.directiveVariableNames)
            }
        }
    }

    func markerKeys(for typename: String? = nil, levelsUp: Int? = 0) -> [String] {
        switch self {
        case .marker(let key, let types, let depth):
            if let levelsUp, depth != levelsUp { return [] }
            if let typename, !types.contains(typename) { return [] }
            return [key]
        case .and(let conditions), .or(let conditions):
            return conditions.flatMap { $0.markerKeys(for: typename, levelsUp: levelsUp) }
        default: return []
        }
    }

    func dependsOnAncestor(matching: (Int) -> Bool = { _ in true }) -> Bool {
        switch self {
        case .marker(_, _, let depth), .typename(_, let depth): depth > 0 && matching(depth)
        case .always, .never, .include, .skip: false
        case .and(let conditions), .or(let conditions):
            conditions.contains { $0.dependsOnAncestor(matching: matching) }
        }
    }
}
