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
    /// A conditional field already carries its own absence unless a sibling can supply it.
    func needsSelectionFlag(_ item: ResolvedSelection) -> Bool {
        guard item.condition != .always, item.condition != .never else { return false }
        switch item {
        case .field: return false
        case .membership(let key?, let condition): return self[key]?.condition != condition
        case .fragmentSpread, .membership: return true
        }
    }

    /// Keep the original membership for each conditional projection even when
    /// another path supplies the very same fields unconditionally.
    fileprivate func scoped(to fragment: String) -> Self {
        var result = self
        var scopedFlags = Set<SelectionCondition>()
        for (key, item) in self {
            let fieldKey: String?
            switch item {
            case .field(var field, let condition):
                field.type = field.type.mappingSelectionSets { $0.scoped(to: fragment) }
                result[key] = .field(field, condition: condition)
                guard condition != .always, condition != .never else { continue }
                fieldKey = key
            case .membership(.some, _):
                // A payload can specialize a field's availability independently of other flags.
                guard needsSelectionFlag(item) else { continue }
                fieldKey = nil
            case .membership(nil, _), .fragmentSpread:
                // Only the first use supplies the shared flag to the enclosing projection.
                guard needsSelectionFlag(item), scopedFlags.insert(item.condition).inserted else { continue }
                fieldKey = nil
            }
            // Spread keys already include "..." and cannot collide with field aliases.
            let path = fragment + "." + key
            result[path] = .membership(field: fieldKey, condition: item.condition)
        }
        return result
    }
}
