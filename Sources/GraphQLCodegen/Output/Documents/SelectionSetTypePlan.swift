import OrderedCollections

struct SelectionSetTypePlan {
    struct Declaration {
        enum Origin {
            case codingKeys
            case responseKey(String)
        }

        let name: SwiftTypeIdentifier
        let origin: Origin
    }

    static func fragmentPropertyName(for fragment: String) -> String {
        "__as" + fragment.capitalizedFirst
    }

    static func reserveFragmentProperty(for fragment: String, in names: inout Set<String>) throws -> String {
        let name = fragmentPropertyName(for: fragment)
        guard names.insert(name).inserted else {
            throw Codegen.Error(description: """
            Fragment '...\(fragment)' conflicts with another selection at Swift property '\(name)'.
            Rename the fragment or change the field alias.
            """)
        }
        return name
    }

    let hasConditionalMembership: Bool
    let declarations: [Declaration]
    let fields: [ResolvedField]
    let markerKeys: OrderedSet<String>

    init(
        selectionSet: ResolvedSelectionSet,
        markerKeys: OrderedSet<String> = [],
    ) {
        var hasConditionalMembership = false
        var declarations: [Declaration] = []
        var fields: [ResolvedField] = []
        var markerKeys = markerKeys
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, _):
                fields.append(field)
                if field.type.unwrappedMap() != nil {
                    declarations.append(
                        Declaration(
                            name: SwiftTypeIdentifier(capitalizing: responseKey),
                            origin: .responseKey(responseKey),
                        ),
                    )
                }
            case .fragmentSpread(_, let condition), .membership(_, let condition):
                if condition != .always {
                    hasConditionalMembership = true
                    markerKeys.formUnion(condition.markerKeys())
                }
            }
        }
        if !fields.isEmpty || !markerKeys.isEmpty {
            declarations.append(Declaration(name: .codingKeys, origin: .codingKeys))
        }
        self.hasConditionalMembership = hasConditionalMembership
        self.declarations = declarations
        self.fields = fields
        self.markerKeys = markerKeys
    }
}
