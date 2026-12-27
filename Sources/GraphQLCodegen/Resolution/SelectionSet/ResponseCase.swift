import OrderedCollections

struct ResponseCase: Sendable {
    /// A nil typename represents all other implementations.
    let typename: String?
    let caseName: String
    let typeName: String
    let selection: ResolvedSelectionSet
    let specializedFields: Set<String>
    let markerKeys: OrderedSet<String>
}

extension ResolvedSelectionSet {
    var responseCases: [ResponseCase] {
        guard case .field(let field, _) = self["__typename"] else { return [] }
        return field.responseCases
    }

    /// Ancestor conditions resolved by a case need no runtime decoding context.
    var modelSelections: [ResolvedSelection] {
        let cases = responseCases
        guard let fallback = cases.last else { return Array(values) }
        var selections = Array(fallback.selection.values)
        for payload in cases.dropLast() {
            for (key, item) in payload.selection {
                // A shared field can still depend on an ancestor in just one case.
                if case .field = item,
                   !payload.specializedFields.contains(key),
                   fallback.selection[key]?.condition == item.condition { continue }
                selections.append(item)
            }
        }
        return selections
    }

    /// Even the fallback may have interface-specific fields. Exclude all type
    /// refinements when computing the fields available on the enum itself.
    var commonSelection: Self {
        specializing(.common, depth: 0)
    }

    private var specializedKeys: Set<String> {
        Set(compactMap { key, item -> String? in
            guard case .field(let field, _) = item,
                  let child = field.type.unwrappedMap(),
                  TypeMatch.common.resolve(item.condition, depth: 0) == .never || child.dependsOnParent(at: 1) else { return nil }
            return key
        })
    }

    /// Plan only after merging every spread. Validation, model generation and
    /// fragment projections then consume the same cases.
    func planningCases() -> Self {
        var planned = mapValues { item in
            guard case .field(var field, let condition) = item else { return item }
            field.type = field.type.mappingSelectionSets { $0.planningCases() }
            return ResolvedSelection.field(field, condition: condition)
        }
        guard case .field(var discriminator, let availability) = self["__typename"],
              !discriminator.refinements.isEmpty else { return planned }
        let names = discriminator.refinements.keys
        // Keep the case name independent of any nested types introduced by field aliases.
        var caseNames = Set<String>()
        var typeNames = Set(compactMap { key, item -> String? in
            guard case .field(let field, _) = item, field.type.unwrappedMap() != nil else { return nil }
            return key.capitalizedFirst
        })
        typeNames.insert(SwiftTypeIdentifier.codingKeys.unescaped)
        let specialized = specializedKeys
        discriminator.responseCases = (names.map(Optional.some) + [nil]).map { typename in
            let match = typename.map(TypeMatch.concrete) ?? .other
            let fields = planned.specializing(match, depth: 0)
            let preferred = typename?.capitalizedFirst ?? "Other"
            let caseName = SwiftTypeNames.availableAlias(
                preferred.prefix(1).lowercased() + preferred.dropFirst(),
                avoiding: caseNames.contains,
            )
            let typeName = SwiftTypeNames.availableAlias(preferred, avoiding: typeNames.contains)
            caseNames.insert(caseName)
            typeNames.insert(typeName)
            return ResponseCase(
                typename: typename,
                caseName: identifier(caseName),
                typeName: typeName,
                selection: fields,
                specializedFields: typename == nil ? fields.specializedKeys : specialized,
                markerKeys: OrderedSet(values.flatMap { $0.markerKeys(for: typename) }),
            )
        }
        planned["__typename"] = .field(discriminator, condition: availability)
        return planned
    }

    private func dependsOnParent(at depth: Int) -> Bool {
        let matches = { (levelsUp: Int) in levelsUp == depth }
        return values.contains { item in
            if item.condition.dependsOnAncestor(matching: matches) { return true }
            guard case .field(let field, _) = item else { return false }
            if field.refinements.values.contains(where: { $0.dependsOnAncestor(matching: matches) }) { return true }
            return field.type.unwrappedMap()?.dependsOnParent(at: depth + 1) == true
        }
    }

    private func specializing(_ match: TypeMatch, depth: Int) -> Self {
        compactMapValues { item in
            let condition = match.resolve(item.condition, depth: depth)
            guard condition != .never else { return nil }
            guard case .field(var field, _) = item else { return item.withCondition(condition) }
            if depth > 0, !field.refinements.isEmpty {
                field.responseCases = []
                field.refinements = field.refinements.compactMapValues {
                    let resolved = match.resolve($0, depth: depth)
                    return resolved == .never ? nil : resolved
                }
            }
            field.type = field.type.mappingSelectionSets { nested in
                if depth == 0 {
                    guard nested.dependsOnParent(at: 1) else { return nested }
                    return nested.specializing(match, depth: 1).planningCases()
                }
                return nested.specializing(match, depth: depth + 1)
            }
            return .field(field, condition: condition)
        }
    }
}

private enum TypeMatch {
    case concrete(String)
    case other
    case common

    func resolve(_ condition: SelectionCondition, depth: Int) -> SelectionCondition {
        switch condition {
        case .marker(_, .some(let types), levelsUp: depth):
            switch self {
            case .concrete(let name): return types.contains(name) ? .always : .never
            case .other: return condition
            case .common: return .never
            }
        case .marker(_, nil, levelsUp: depth):
            if case .common = self { return .never }
            return condition
        case .typename(let name) where depth == 0,
             .ancestorTypename(let name, levelsUp: depth):
            guard case .concrete(let typename) = self else { return .never }
            return name == typename ? .always : .never
        case .and(let parts): return .all(parts.map { resolve($0, depth: depth) })
        case .or(let parts): return .any(parts.map { resolve($0, depth: depth) })
        default: return condition
        }
    }
}
