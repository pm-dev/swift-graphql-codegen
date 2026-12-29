struct SelectionSetTypePlan {
    struct NestedType {
        let responseKey: String
        let name: SwiftTypeIdentifier
        let selection: ResolvedSelectionSet
    }

    let nestedTypes: [NestedType]

    var names: [String] {
        nestedTypes.map(\.name.unescaped) + [SwiftTypeIdentifier.codingKeys.unescaped]
    }

    init(selectionSet: ResolvedSelectionSet) {
        self.nestedTypes = selectionSet.compactMap { key, item in
            guard case .field(let field, _) = item, let nested = field.type.unwrappedMap() else { return nil }
            return NestedType(responseKey: key, name: SwiftTypeIdentifier(capitalizing: key), selection: nested)
        }
    }
}
