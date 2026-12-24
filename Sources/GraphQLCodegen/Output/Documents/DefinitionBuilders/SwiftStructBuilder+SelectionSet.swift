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
        models.configuration.output.typeNames.nested.formUnion(typePlan.declarations.map(\.name.unescaped))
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
           selectionSet.values.contains(where: { $0.condition != .always }) ||
           typePlan.fields.contains(where: { needsAncestorContext($0) }) {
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
        for key in typePlan.markerKeys {
            codingKeysEnum?.addCase(description: nil, deprecation: nil, name: key)
            if preserveMarkers {
                initializerBody
                    .append("self.\(key) = try container.decodeIfPresent(\(decodingTypes[.string]).self, forKey: .\(key))")
            }
        }
        if selectionSet.values.contains(where: { $0.condition.dependsOnDirectiveVariables }) {
            initializerBody += SelectionCondition.decodingContextGuard(
                error: decodingTypes[.decodingError],
                indentation: configuration.output.indentation.string
            )
        }
        let propertyNames = Set(selectionSet.keys.map(identifier))
        var decodingSelections = Array(selectionSet)
        if hasNonnilTypenameField,
           let typenameIndex = decodingSelections.firstIndex(where: { $0.key == "__typename" }) {
            let typenameSelection = decodingSelections.remove(at: typenameIndex)
            decodingSelections.insert(typenameSelection, at: 0)
        }
        for (responseKey, selection) in decodingSelections {
            switch selection {
            case .field(let field, let condition):
                let nestedSelectionSet = field.type.unwrappedMap()
                let type = field.sourceTypeName(responseKey: responseKey, types: decodingTypes)
                let name = type.namedType
                let isShadowed = propertyNames.contains(name)
                // Swift treats Self.Type and Self.Protocol as metatypes even with escaped names.
                let qualify = isShadowed && nestedSelectionSet != nil && !decodingTypes.isShadowed("Self")
                    && name != identifier("Type") && name != identifier("Protocol")
                var typeName = type.required.formatted(qualifiedBySelf: qualify)
                if isShadowed && !qualify {
                    // Resolve the type outside the expression where a property can hide it.
                    var alias = "__Decoded_\(responseKey)"
                    while decodingTypes.isShadowed(alias) { alias = "_" + alias }
                    initializerBody.append("typealias \(alias) = \(typeName)")
                    typeName = alias
                }
                let method = field.type.isOptional ? "decodeIfPresent" : "decode"
                var decode = "try container.\(method)(\(typeName).self, forKey: .\(identifier(responseKey)))"
                if needsAncestorContext(field) {
                    let parentTypename = hasNonnilTypenameField ? (concreteType.map { "\"\($0)\"" } ?? "__typename") : "nil"
                    let keys = typePlan.markerKeys.isEmpty ? "" : ", keys: container.allKeys.map { $0.stringValue }"
                    decode = "try GraphQLResponseDecodingContext.withAncestorTypename(\(parentTypename)\(keys)) { \(decode) }"
                }
                codingKeysEnum?.addCase(description: nil, deprecation: nil, name: responseKey)
                initializerBody.append("self.\(identifier(responseKey)) = \(condition.selecting(decode))")
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                guard condition != .always else { continue }
                if condition.requiresCurrentTypename, !hasNonnilTypenameField {
                    throw SelectionSetError.fragmentSpreadNeedsTypename(fragmentSpread: name)
                }
                initializerBody.append("self.\(membershipKey(name)) = \(condition.decodingSource)")
            }
        }
        if let codingKeysEnum {
            initializerBody = codingKeysEnum.build(configuration: configuration) + initializerBody
        }
        addDecoder(initializerBody, decoderType: types[.decoder], indentation: configuration.output.indentation.string)
    }

    /// Pass context only if a descendant reads this object or one of its ancestors.
    private func needsAncestorContext(_ field: ResolvedField, depth: Int = 1) -> Bool {
        guard let nested = field.type.unwrappedMap() else { return false }
        return nested.modelSelections.contains { selection in
            if selection.condition.dependsOnAncestor(matching: { $0 >= depth }) { return true }
            guard case .field(let child, _) = selection else { return false }
            return needsAncestorContext(child, depth: depth + 1)
        }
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
