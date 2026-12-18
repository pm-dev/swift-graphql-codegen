extension SwiftStructBuilder {
    mutating func addSelectionSet(
        _ selectionSet: ResolvedSelectionSet,
        payload: ResponseCase? = nil,
        using models: ResponseModelBuilder
    ) throws {
        let conformances = models.conformances
        let isPublic = models.isPublic
        let typePlan = SelectionSetTypePlan(
            selectionSet: selectionSet,
            conformances: conformances,
            markerKeys: payload?.markerKeys ?? []
        )
        var models = models
        models.configuration.output.typeNames.shadowed.formUnion(typePlan.declarations.map(\.name.unescaped))
        let configuration = models.configuration
        let types = configuration.output.typeNames
        let source = selectionSet
        var selectionSet = try selectionSet.withSwiftPropertyNames()
        var projections: [[String]] = []
        if let typename = payload?.typename {
            selectionSet.removeValue(forKey: "__typename")
            let access = isPublic ? "public " : ""
            projections.append(["\(access)var __typename: \(types[.string]) { \"\(typename)\" }"])
        }

        let initialized: PropertyValue.Initialized? = configuration.output.documents
            .memberwiseInitializer ? .direct(defaultValue: nil) : nil
        let hasNonnilTypenameField = selectionSet["__typename"]?.condition == .always
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, let condition):
                let conditionalField = condition == .always ? field : field.asOptional()
                addProperty(
                    description: field.description,
                    deprecation: field.deprecation,
                    isPublic: isPublic,
                    isStatic: false,
                    immutable: models.immutable || responseKey == "__typename",
                    name: responseKey,
                    value: .unassigned(
                        type: conditionalField.sourceTypeName(responseKey: responseKey, types: types).formatted(),
                        initialized: initialized
                    ),
                    separated: field.description?.isEmpty == false || field.deprecation != nil
                )
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                if condition != .always {
                    addMembershipProperty(membershipKey(name), type: types[.bool], initialized: initialized)
                }
                guard case .fragmentSpread = selection else { continue }
                guard let target = models.context.fragments[name] else {
                    throw Codegen.Error(description: "Missing fragment \(name)")
                }
                let projection = SelectionProjectionBuilder(
                    configuration: configuration,
                    preserveMarkers: configuration.output.documents.fragments.conformances.includesEncodable
                )
                let lines = try projection.fragment(
                    named: name,
                    condition: condition,
                    target: target,
                    source: source,
                    sourceCase: payload
                )
                projections.append(lines)
            }
        }
        for (key, selection) in selectionSet where payload == nil || payload?.specializedFields.contains(key) == true {
            if let nested = try models.nestedType(key, selection) {
                addNestedType(nested)
            }
        }
        // Only wire fields belong in synthesized encoding. Membership flags also
        // depend on directives and are recomputed by the decoder.
        let preserveMarkers = configuration.output.documents.preservesMarkers(for: conformances)
        if preserveMarkers {
            for marker in typePlan.markerKeys {
                addMembershipProperty(marker, type: types[.string] + "?", initialized: initialized)
            }
        }
        addComputedProperties(projections)
        let hasCodingKeys = conformances.includesEncodable && typePlan.hasConditionalMembership
        if hasCodingKeys {
            let indent = configuration.output.indentation.string
            let keys = selectionSet.compactMap { key, selection -> String? in
                guard case .field = selection else { return nil }
                return key
            } + Array(typePlan.markerKeys)
            addExtensionMember(
                ["private enum CodingKeys: \(types[.codingKey]) {"] +
                    keys.map { indent + "case " + identifier($0) } + ["}"]
            )
        }
        if conformances.includesDecodable,
           typePlan.hasConditionalMembership || ancestorFragment(in: selectionSet) != nil {
            try addDecodableInitializer(
                selectionSet,
                typePlan: typePlan,
                preserveMarkers: preserveMarkers,
                hasCodingKeys: hasCodingKeys,
                hasNonnilTypenameField: hasNonnilTypenameField || payload?.typename != nil,
                concreteType: payload?.typename,
                configuration: configuration
            )
        }
    }

    private mutating func addMembershipProperty(_ name: String, type: String, initialized: PropertyValue.Initialized?) {
        addProperty(
            description: nil,
            deprecation: nil,
            isPublic: false,
            isStatic: false,
            immutable: true,
            name: name,
            value: .unassigned(type: type, initialized: initialized),
            separated: false
        )
    }

    private mutating func addDecodableInitializer(
        _ selectionSet: ResolvedSelectionSet,
        typePlan: SelectionSetTypePlan,
        preserveMarkers: Bool,
        hasCodingKeys: Bool,
        hasNonnilTypenameField: Bool,
        concreteType: String?,
        configuration: Configuration
    ) throws {
        let types = configuration.output.typeNames
        let currentTypenameFragment = ancestorFragment(in: selectionSet, levelsUp: 0)
        if let currentTypenameFragment, !hasNonnilTypenameField {
            throw SelectionSetError.fragmentSpreadNeedsTypename(fragmentSpread: currentTypenameFragment)
        }

        var initializerBody: [String] = []
        let needsContainer = !typePlan.fields.isEmpty || !typePlan.markerKeys.isEmpty
        if needsContainer {
            initializerBody.append(
                "let container = try decoder.container(keyedBy: \(SwiftTypeIdentifier.codingKeys.source).self)"
            )
        }
        var codingKeysEnum = needsContainer && !hasCodingKeys ? SwiftEnumBuilder(
            description: nil,
            isPublic: false,
            name: SwiftTypeIdentifier.codingKeys.source,
            conformances: [types[.codingKey]]
        ) : nil
        let decodingTypes = types.shadowing(selectionSet.keys)
        let decodingError = decodingTypes[.decodingError]
        for key in typePlan.markerKeys {
            codingKeysEnum?.addCase(description: nil, deprecation: nil, name: key)
            if preserveMarkers {
                initializerBody
                    .append("self.\(key) = try container.decodeIfPresent(\(decodingTypes[.string]).self, forKey: .\(key))")
            }
        }
        let propertyNames = Set(selectionSet.keys.map(identifier))
        var decodingSelections = Array(selectionSet)
        if currentTypenameFragment != nil,
           let typenameIndex = decodingSelections.firstIndex(where: { $0.key == "__typename" }) {
            let typenameSelection = decodingSelections.remove(at: typenameIndex)
            decodingSelections.insert(typenameSelection, at: 0)
        }
        for (responseKey, selection) in decodingSelections {
            switch selection {
            case .field(let field, let condition):
                var assignment = "self.\(identifier(responseKey)) = "
                let nestedSelectionSet = field.type.unwrappedMap()
                let type = field.sourceTypeName(responseKey: responseKey, types: decodingTypes)
                let name = type.namedType
                let isShadowed = propertyNames.contains(name)
                // Swift treats Self.Type and Self.Protocol as metatypes even with escaped names.
                let qualify = isShadowed && nestedSelectionSet != nil && !decodingTypes.shadowed.contains("Self")
                    && name != identifier("Type") && name != identifier("Protocol")
                let optional = condition != .always || field.type.isOptional
                var typeName = type.required.formatted(qualifiedBySelf: qualify)
                if isShadowed && !qualify {
                    // Resolve the type outside the expression where a property can hide it.
                    var alias = "__Decoded_\(responseKey)"
                    while decodingTypes.shadowed.contains(alias) { alias = "_" + alias }
                    initializerBody.append("typealias \(alias) = \(typeName)")
                    typeName = alias
                }
                let method = optional ? "decodeIfPresent" : "decode"
                let decode = "try container.\(method)(\(typeName).self, forKey: .\(identifier(responseKey)))"
                if let nestedSelectionSet,
                   ancestorFragment(in: nestedSelectionSet) != nil {
                    let parentTypename = currentTypenameFragment == nil ? "nil" :
                        (concreteType.map { "\"\($0)\"" } ?? "__typename")
                    let keys = typePlan.markerKeys.isEmpty ? "" : ", keys: container.allKeys.map { $0.stringValue }"
                    assignment.append(
                        "try GraphQLResponseDecodingContext.withAncestorTypename(\(parentTypename)\(keys)) { \(decode) }"
                    )
                } else {
                    assignment.append(decode)
                }
                codingKeysEnum?.addCase(description: nil, deprecation: nil, name: responseKey)
                initializerBody.append(assignment)
            case .fragmentSpread, .membership: break
            }
        }
        if selectionSet.contains(where: { _, selection in
            if case .field = selection { return false }
            return selection.condition.dependsOnDirectiveVariables
        }) {
            let indentation = configuration.output.indentation.string
            initializerBody.append(contentsOf: [
                "guard let fragmentDecodingContext = " +
                    "decoder.userInfo[.graphQLResponseDecodingContext] as? GraphQLResponseDecodingContext else {",
                "\(indentation)throw \(decodingError).dataCorrupted(\(decodingError).Context(",
                "\(indentation)\(indentation)codingPath: decoder.codingPath,",
                "\(indentation)\(indentation)debugDescription: \"Conditional fragments require operation directive variables.\"",
                "\(indentation)))",
                "}",
            ])
        }
        var checks: [String] = []
        for (key, selection) in selectionSet {
            if case .membership(let path, let condition) = selection {
                if condition != .always {
                    initializerBody.append("self.\(membershipKey(path)) = \(fragmentConditionSource(condition))")
                }
                continue
            }
            guard case .fragmentSpread(let name, let condition) = selection, condition != .always else { continue }
            if condition.requiresCurrentTypename, !hasNonnilTypenameField {
                throw SelectionSetError.fragmentSpreadNeedsTypename(fragmentSpread: name)
            }
            let flag = membershipKey(name)
            initializerBody.append("self.\(flag) = \(fragmentConditionSource(condition))")
            checks
                .append(
                    "if \(flag), \(key) == nil { throw \(decodingError).dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: \"Missing required fields for ...\(name)\")) }"
                )
        }
        initializerBody += checks
        if let codingKeysEnum {
            initializerBody = codingKeysEnum.build(configuration: configuration) + initializerBody
        }
        addDecoder(initializerBody, decoderType: types[.decoder], indentation: configuration.output.indentation.string)
    }

    private func fragmentConditionSource(_ condition: SelectionCondition) -> String {
        switch condition {
        case .always: return "true"
        case .never: return "false"
        case .abstract(let types, let depth):
            return fragmentConditionSource(.any(types.sorted().map {
                depth == 0 ? .typename($0) : .ancestorTypename($0, levelsUp: depth)
            }))
        case .marker(let key, _, 0): return "container.contains(.\(key))"
        case .marker(let key, _, let depth):
            return "GraphQLResponseDecodingContext.ancestorContains(\"\(key)\", levelsUp: \(depth))"
        case .typename(let typename):
            return "__typename == \(SwiftSource(value: typename).singleLineStringLiteral)"
        case .ancestorTypename(let typename, let levelsUp):
            return "GraphQLResponseDecodingContext.ancestorTypename(levelsUp: \(levelsUp)) == " +
                SwiftSource(value: typename).singleLineStringLiteral
        case .include(let variable):
            return "fragmentDecodingContext.directiveVariables[\(SwiftSource(value: variable).singleLineStringLiteral)] == true"
        case .skip(let variable):
            return "fragmentDecodingContext.directiveVariables[\(SwiftSource(value: variable).singleLineStringLiteral)] != true"
        case .and(let conditions):
            return "(" + conditions.map(fragmentConditionSource).joined(separator: " && ") + ")"
        case .or(let conditions):
            return "(" + conditions.map(fragmentConditionSource).joined(separator: " || ") + ")"
        }
    }

    private func ancestorFragment(
        in selectionSet: ResolvedSelectionSet,
        levelsUp: Int? = nil
    ) -> String? {
        for selection in selectionSet.modelSelections {
            switch selection {
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                if condition.dependsOnAncestor(levelsUp: levelsUp, includeMarkers: levelsUp == nil) { return name }
            case .field(let field, _):
                guard let nestedSelectionSet = field.type.unwrappedMap() else { continue }
                let nextLevelsUp = levelsUp.map { $0 + 1 }
                if let name = ancestorFragment(in: nestedSelectionSet, levelsUp: nextLevelsUp) {
                    return name
                }
            }
        }
        return nil
    }
}

extension ResolvedSelectionSet {
    func withSwiftPropertyNames() throws -> Self {
        var names = Set(keys)
        var properties = Self()
        for (key, selection) in self {
            switch selection {
            case .field:
                properties[key] = selection
            case .membership(let path, _):
                guard names.insert(membershipKey(path)).inserted else {
                    throw Codegen.Error(description: "Fragment membership conflicts with an alias for \(path).")
                }
                properties[key] = selection
            case .fragmentSpread(let fragment, _):
                let name = try SelectionSetTypePlan.reserveFragmentProperty(for: fragment, in: &names)
                guard selection.condition == .always || names.insert(membershipKey(fragment)).inserted else {
                    throw Codegen.Error(description: "Fragment membership conflicts with an alias for ...\(fragment).")
                }
                properties[name] = selection
            }
        }
        return properties
    }
}
