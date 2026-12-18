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
            case .field(var field, let condition):
                field.type = try field.type.mappingSelectionSets { try resolve($0) }
                try result.addSelection(.field(field, condition: condition), responseKey: key)
            case .fragmentSpread(let name, let condition):
                try result.addSelection(selection, responseKey: key)
                for (responseKey, child) in try resolve(name) {
                    let combined = SelectionCondition.all([condition, child.condition])
                    try result.addSelection(child.withCondition(combined), responseKey: responseKey)
                }
            }
        }
        return result
    }
}
