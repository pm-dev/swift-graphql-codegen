import OrderedCollections

/// Expand a validated, acyclic fragment graph once per definition. Keep spread entries
/// alongside their fields so callers can distinguish selection from field presence.
struct FragmentExpansion {
    let fragments: [String: ResolvedFragment]

    private var expanded: [String: ResolvedSelectionSet] = [:]

    init(fragments: [String: ResolvedFragment]) {
        self.fragments = fragments
    }

    mutating func resolve(_ name: String) throws -> ResolvedSelectionSet {
        if let cached = expanded[name] { return cached }
        guard let fragment = fragments[name] else {
            throw Codegen.Error(description: "Unable to resolve fragment \(name)")
        }
        let result = try resolve(fragment.resolvedSelectionSet)
        expanded[name] = result
        return result
    }

    mutating func resolve(_ selections: ResolvedSelectionSet) throws -> ResolvedSelectionSet {
        var result = ResolvedSelectionSet()
        for (key, selection) in selections {
            switch selection {
            case .membership: break
            case .field(var field, let condition):
                field.type = try field.type.mappingSelectionSets { try resolve($0) }
                try result.addSelection(.field(field, condition: condition), responseKey: key)
            case .fragmentSpread(let name, let condition):
                try result.addSelection(selection, responseKey: key)
                for (responseKey, child) in try resolve(name).scoped(to: name) {
                    let combined = SelectionCondition.all([condition, child.condition])
                    try result.addSelection(child.withCondition(combined), responseKey: responseKey)
                }
            }
        }
        return result
    }
}

extension ResolvedSelectionSet {
    /// Keep the original membership for each conditional projection even when
    /// another path supplies the very same fields unconditionally.
    fileprivate func scoped(to fragment: String) -> Self {
        var result = self
        for (key, item) in self {
            switch item {
            case .field(var field, let condition):
                field.type = field.type.mappingSelectionSets { $0.scoped(to: fragment) }
                result[key] = .field(field, condition: condition)
                if condition.isFieldDirective {
                    let path = fieldMembershipPath(fragment: fragment, key: key)
                    result[path] = .membership(path, condition: condition)
                }
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                guard condition != .always else { continue }
                let path = fragment + "." + name
                result[path] = .membership(path, condition: condition)
            }
        }
        return result
    }
}

/// An empty component distinguishes a response key from a nested spread with the same name.
func fieldMembershipPath(fragment: String, key: String) -> String {
    fragment + ".." + key
}

extension SelectionCondition {
    /// Type refinements are handled by the existing response cases and spread markers.
    var isFieldDirective: Bool {
        switch self {
        case .include, .skip, .never: true
        case .and(let parts), .or(let parts): parts.allSatisfy(\.isFieldDirective)
        default: false
        }
    }
}
