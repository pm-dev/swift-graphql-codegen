import OrderedCollections

/// Expand a validated, acyclic fragment graph once per definition. Only projections
/// need to distinguish selection of a spread from the presence of its fields.
struct FragmentExpansion {
    let fragments: [String: ResolvedFragment]
    let fragmentMode: Configuration.Output.Documents.FragmentMode

    private var expanded: [String: ResolvedSelectionSet] = [:]

    init(fragments: [String: ResolvedFragment], fragmentMode: Configuration.Output.Documents.FragmentMode) {
        self.fragmentMode = fragmentMode
        self.fragments = fragments
    }

    mutating func resolve(_ selections: ResolvedSelectionSet) throws -> ResolvedSelectionSet {
        let merged = try expand(selections)
        guard fragmentMode == .masked else { return merged }
        return merged.maskingFields(direct: selections)
    }

    /// Only fragments reached while expanding operations need a standalone Swift model.
    func projection(for fragment: ResolvedFragment) -> ResolvedFragment? {
        guard let fields = expanded[fragment.fragment.ast.name.value] else { return nil }
        return ResolvedFragment(
            fragment: fragment.fragment,
            sourceText: fragment.sourceText,
            resolvedSelectionSet: fields.planningCases(),
        )
    }

    private mutating func resolve(_ name: String) throws -> ResolvedSelectionSet {
        if let cached = expanded[name] { return cached }
        guard let fragment = fragments[name] else {
            throw Codegen.Error(description: "Unable to resolve fragment \(name)")
        }
        let result = try resolve(fragment.resolvedSelectionSet)
        expanded[name] = result
        return result
    }

    private mutating func expand(_ selections: ResolvedSelectionSet) throws -> ResolvedSelectionSet {
        var result = ResolvedSelectionSet()
        for (key, selection) in selections {
            switch selection {
            case .membership: break
            case .field(var field, let condition):
                field.type = try field.type.mappingSelectionSets { try expand($0) }
                try result.addSelection(.field(field, condition: condition), responseKey: key)
            case .fragmentSpread(let name, let condition):
                if fragmentMode.generatesProjections {
                    try result.addSelection(selection, responseKey: key)
                }
                let fields = try resolve(name)
                let children = fragmentMode.generatesProjections ? fields.scoped(to: name) : fields
                for (responseKey, child) in children {
                    try result.addSelection(child.conditioned(by: condition), responseKey: responseKey)
                }
            }
        }
        return result
    }
}

extension ResolvedSelectionSet {
    /// A conditional field already carries its own absence unless a sibling can supply it.
    func needsSelectionFlag(_ item: ResolvedSelection) -> Bool {
        guard item.condition != .always else { return false }
        switch item {
        case .field: return false
        case .membership(let key?, let condition): return self[key]?.condition != condition
        case .fragmentSpread, .membership: return true
        }
    }

    /// Before expansion the selection set already includes inline fragments. Its fields
    /// describe what the caller can read independently of any named projection.
    fileprivate func maskingFields(direct: Self) -> Self {
        var result = self
        for (key, item) in self {
            guard case .field(var field, let condition) = item else { continue }
            guard field.refinements.isEmpty else { continue }
            field.type = field.type.mappingSelectionSets { nested in
                if case .field(let child, _) = direct[key] {
                    return nested.maskingFields(direct: child.type.unwrappedMap() ?? [:])
                }
                return nested.maskingFields(direct: [:])
            }
            let selected = direct[key]?.condition
            if selected != .always, selected != condition {
                field.isMasked = true
                if let selected {
                    result[directFieldPath(key)] = .membership(field: key, condition: selected)
                }
            }
            result[key] = .field(field, condition: condition)
        }
        return result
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
                field.isMasked = false
                field.projectedBy.insert(fragment)
                field.type = field.type.mappingSelectionSets { $0.scoped(to: fragment) }
                result[key] = .field(field, condition: condition)
                guard condition != .always else { continue }
                fieldKey = key
            case .membership(.some, _):
                if key.hasPrefix(".") { result.removeValue(forKey: key) }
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

/// A direct selection can differ from the merged field and from a spread with the same name.
func directFieldPath(_ key: String) -> String { "." + key }
