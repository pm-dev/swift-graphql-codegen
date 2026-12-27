extension SwiftStructBuilder {
    mutating func addSelectionSet(
        _ selectionSet: ResolvedSelectionSet,
        payload: ResponseCase? = nil,
        using models: ResponseModelBuilder,
    ) throws {
        let encodable = models.conformances.includesEncodable
        let isPublic = models.isPublic
        let typePlan = SelectionSetTypePlan(
            selectionSet: selectionSet,
            markerKeys: payload?.markerKeys ?? [],
        )
        var models = models
        models.configuration.output.typeNames.nested.formUnion(typePlan.declarations.map(\.name.unescaped))
        let configuration = models.configuration
        let types = configuration.output.typeNames
        let source = selectionSet
        let properties = SelectionProperties(source) { models.externalProjectionFile(for: $0) != nil }
        var selectionSet = try selectionSet.withSwiftPropertyNames()
        var projections: [[String]] = []
        if let typename = payload?.typename {
            selectionSet.removeValue(forKey: "__typename")
            let access = isPublic ? "public " : ""
            projections.append(["\(access)var __typename: \(types[.string]) { \"\(typename)\" }"])
        }

        let hasNonnilTypenameField = selectionSet["__typename"]?.condition == .always
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, let condition):
                let conditionalField = condition == .always ? field : field.asOptional()
                addProperty(
                    description: field.description,
                    deprecation: field.deprecation,
                    isStatic: false,
                    name: responseKey,
                    value: .unassigned(type: conditionalField.sourceTypeName(responseKey: responseKey, types: types).formatted()),
                    separated: field.description?.isEmpty == false || field.deprecation != nil,
                )
            case .membership: continue
            case .fragmentSpread(let name, let condition):
                if condition == .never {
                    let access = isPublic ? "public " : ""
                    projections.append(["\(access)var \(responseKey): \(types.fragmentType(name))? { nil }"])
                    continue
                }
                let destination = models.externalProjectionFile(for: name)
                guard let target = models.context.fragments[name] else {
                    throw Codegen.Error(description: "Missing fragment \(name)")
                }
                let projection = SelectionProjectionBuilder(
                    configuration: configuration,
                    preserveMarkers: encodable,
                    external: destination != nil,
                )
                let lines = try projection.fragment(
                    named: name,
                    flag: condition == .always ? nil : properties.flagName(for: condition, external: projection.external),
                    target: target,
                    source: source,
                    sourceCase: payload,
                )
                if let destination {
                    addExtensionMember(lines, in: destination)
                } else {
                    projections.append(lines)
                }
            }
        }
        for (key, selection) in selectionSet where payload == nil || payload?.specializedFields.contains(key) == true {
            if let nested = try models.nestedType(key, selection) {
                addNestedType(nested)
            }
        }
        for flag in properties.flags.values {
            addStorageProperty(flag.name, type: types[.bool], isFileprivate: true)
            if flag.needsReader {
                projections.append(["var \(flag.reader): \(types[.bool]) { \(flag.name) }"])
            }
        }
        // Only wire fields belong in synthesized encoding. Membership flags also
        // depend on directives and are recomputed by the decoder.
        if encodable {
            for marker in typePlan.markerKeys {
                addStorageProperty(marker, type: types[.string] + "?")
            }
        }
        addComputedProperties(projections)
        let needsDecoder = !properties.flags.isEmpty || selectionSet.values.contains {
            guard case .field(let field, let condition) = $0 else { return false }
            return condition != .always || needsAncestorContext(field)
        }
        guard needsDecoder else { return }
        let keys = selectionSet.compactMap { key, selection -> String? in
            guard case .field = selection else { return nil }
            return identifier(key)
        } + Array(typePlan.markerKeys)
        if !keys.isEmpty || encodable {
            let indent = configuration.output.indentation.string
            addExtensionMember(
                ["private enum CodingKeys: \(types[.codingKey]) {"] +
                    keys.map { indent + "case " + $0 } + ["}"],
            )
        }
        try addDecodableInitializer(
            selectionSet,
            typePlan: typePlan,
            properties: properties,
            preserveMarkers: encodable,
            needsContainer: !keys.isEmpty,
            hasNonnilTypenameField: hasNonnilTypenameField || payload?.typename != nil,
            concreteType: payload?.typename,
            configuration: configuration,
        )
    }

    private mutating func addDecodableInitializer(
        _ selectionSet: ResolvedSelectionSet,
        typePlan: SelectionSetTypePlan,
        properties: SelectionProperties,
        preserveMarkers: Bool,
        needsContainer: Bool,
        hasNonnilTypenameField: Bool,
        concreteType: String?,
        configuration: Configuration,
    ) throws {
        let types = configuration.output.typeNames
        var initializerBody: [String] = []
        if needsContainer {
            initializerBody.append(
                "let container = try decoder.container(keyedBy: \(SwiftTypeIdentifier.codingKeys.source).self)",
            )
        }
        let decodingTypes = types.shadowing(selectionSet.keys)
        if preserveMarkers {
            for key in typePlan.markerKeys {
                initializerBody
                    .append("self.\(key) = try container.decodeIfPresent(\(decodingTypes[.string]).self, forKey: .\(key))")
            }
        }
        let variables = Set(selectionSet.values.flatMap { $0.condition.directiveVariableNames })
        initializerBody += SelectionCondition.decodeDirectiveVariables(variables)
        let propertyNames = Set(selectionSet.keys.map(identifier))
        var decodingSelections = Array(selectionSet)
        if hasNonnilTypenameField,
           let typenameIndex = decodingSelections.firstIndex(where: { $0.key == "__typename" }) {
            let typenameSelection = decodingSelections.remove(at: typenameIndex)
            decodingSelections.insert(typenameSelection, at: 0)
        }
        for (responseKey, selection) in decodingSelections {
            guard case .field(let field, let condition) = selection else { continue }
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
            initializerBody.append("self.\(identifier(responseKey)) = \(condition.selecting(decode))")
        }
        for (condition, flag) in properties.flags {
            if condition.requiresCurrentTypename, !hasNonnilTypenameField {
                throw SelectionSetError.fragmentSpreadNeedsTypename(fragmentSpread: flag.key)
            }
            initializerBody.append("self.\(flag.name) = \(condition.decodingSource)")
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
            case .field, .membership:
                properties[key] = selection
            case .fragmentSpread(let fragment, _):
                let name = try SelectionSetTypePlan.reserveFragmentProperty(for: fragment, in: &names)
                properties[name] = selection
            }
        }
        return properties
    }
}
