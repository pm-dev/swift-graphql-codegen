import OrderedCollections

/// Describes when a field or named fragment is selected relative to its enclosing object.
indirect enum SelectionCondition: Hashable, Sendable {
    case always
    case never
    case typename(String)
    /// Known payloads can resolve local type conditions statically. Other payloads
    /// use the server marker for named spreads, including future implementations.
    case abstract(Set<String>, levelsUp: Int = 0)
    case marker(String, matching: Set<String>?, levelsUp: Int = 0)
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
        case .abstract(let types, let depth): .abstract(types, levelsUp: depth + 1)
        case .marker(let key, let types, let depth): .marker(key, matching: types, levelsUp: depth + 1)
        case .always, .never, .include, .skip: self
        }
    }

    var requiresCurrentTypename: Bool {
        switch self {
        case .typename: true
        case .always, .never, .abstract, .marker, .ancestorTypename, .include, .skip: false
        case .and(let conditions), .or(let conditions): conditions.contains { $0.requiresCurrentTypename }
        }
    }

    var dependsOnDirectiveVariables: Bool {
        switch self {
        case .include, .skip: true
        case .always, .never, .abstract, .marker, .typename, .ancestorTypename: false
        case .and(let conditions), .or(let conditions): conditions.contains { $0.dependsOnDirectiveVariables }
        }
    }

    var directiveVariableNames: Set<String> {
        switch self {
        case .include(let name), .skip(let name): [name]
        case .always, .never, .abstract, .marker, .typename, .ancestorTypename: []
        case .and(let conditions), .or(let conditions):
            conditions.reduce(into: Set<String>()) { names, condition in
                names.formUnion(condition.directiveVariableNames)
            }
        }
    }

    private var requiringServerMarker: Self {
        switch self {
        case .marker(let key, _, 0): .marker(key, matching: nil)
        case .and(let parts): .and(parts.map(\.requiringServerMarker))
        case .or(let parts): .or(parts.map(\.requiringServerMarker))
        default: self
        }
    }

    func markerKeys(for typename: String? = nil) -> [String] {
        switch self {
        case .marker(let key, let types, 0):
            if let typename, let types, !types.contains(typename) { return [] }
            return [key]
        case .and(let conditions), .or(let conditions): return conditions.flatMap { $0.markerKeys(for: typename) }
        default: return []
        }
    }

    func conditioned(by parent: Self) -> Self {
        guard !markerKeys().isEmpty, !parent.dependsOnAncestor(includeMarkers: false) else { return .all([parent, self]) }
        // A marker covers only its own spread path. Other alternatives still need the parent.
        if case .or(let conditions) = self {
            return .any(conditions.map { $0.conditioned(by: parent) })
        }
        // When another path can supply this object, knowing the child's type
        // alone no longer proves that the parent's spread ran.
        return requiringServerMarker
    }

    func dependsOnAncestor(levelsUp: Int? = nil, includeMarkers: Bool = true) -> Bool {
        switch self {
        case .abstract(_, let depth),
             .marker(_, _, let depth): includeMarkers && depth > 0 && (levelsUp == nil || levelsUp == depth)
        case .ancestorTypename(_, let conditionLevelsUp): levelsUp == nil || levelsUp == conditionLevelsUp
        case .always, .never, .typename, .include, .skip: false
        case .and(let conditions), .or(let conditions):
            conditions.contains { $0.dependsOnAncestor(levelsUp: levelsUp, includeMarkers: includeMarkers) }
        }
    }
}
