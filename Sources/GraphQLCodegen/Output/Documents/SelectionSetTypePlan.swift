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

    let declarations: [Declaration]
    let fields: [ResolvedField]
    let hasConditionalMembership: Bool
    let markerKeys: OrderedSet<String>

    init<S: Sequence>(
        selectionSet: ResolvedSelectionSet,
        conformances: S,
        markerKeys: OrderedSet<String> = [],
    ) where S.Element == String {
        var declarations: [Declaration] = []
        var fields: [ResolvedField] = []
        var hasConditionalMembership = false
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
        if !fields.isEmpty || !markerKeys.isEmpty, conformances.contains(where: { conformance in
            SwiftConformanceName(source: conformance).usesCodingKeys
        }) {
            declarations.append(Declaration(name: .codingKeys, origin: .codingKeys))
        }
        self.declarations = declarations
        self.fields = fields
        self.hasConditionalMembership = hasConditionalMembership
        self.markerKeys = markerKeys
    }
}

extension Configuration.Output.Documents {
    func preservesMarkers(for conformances: OrderedSet<String>) -> Bool {
        conformances.includesEncodable || fragments.conformances.includesEncodable
    }
}
