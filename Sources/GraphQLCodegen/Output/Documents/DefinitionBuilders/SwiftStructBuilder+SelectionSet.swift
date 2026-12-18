import OrderedCollections

enum SelectionSetError: Error {
    case fragmentSpreadNeedsTypename(fragmentSpread: String)
    case selectionSetNeedsTypename(field: String, fragmentSpread: String)

    func diagnostic(in document: Document, definition: String) -> Codegen.Error {
        let location: String
        let fragment: String
        switch self {
        case .fragmentSpreadNeedsTypename(let spread):
            location = "on \(definition)"
            fragment = spread
        case .selectionSetNeedsTypename(let field, let spread):
            location = "in selection set under the '\(field)' field"
            fragment = spread
        }
        return Codegen.Error(description: """
        \(document.url)
        '__typename' needed \(location).
        Select an unconditional, unaliased '__typename' here to resolve '...\(fragment)'.
        """)
    }
}

extension SwiftStructBuilder {
    static func nestedType(
        _ responseKey: String,
        _ selection: ResolvedSelection,
        context: DocumentContext,
        immutable: Bool,
        isPublic: Bool,
        conformances: OrderedSet<String>,
        configuration: Configuration
    ) throws -> SwiftTypeBuildable? {
        guard case .field(let field, _) = selection, let map = field.type.unwrappedMap() else { return nil }
        if !map.responseCases.isEmpty {
            return try ResponseEnumBuilder(
                selection: map,
                context: context,
                immutable: immutable,
                isPublic: isPublic,
                conformances: conformances,
                configuration: configuration
            )
            .build(name: SwiftTypeIdentifier(capitalizing: responseKey).source)
        }
        var nestedStruct = SwiftStructBuilder(
            description: nil,
            isPublic: isPublic,
            name: SwiftTypeIdentifier(capitalizing: responseKey).source,
            conformances: conformances.map(configuration.output.typeNames.conformance)
        )
        do {
            try nestedStruct.addSelectionSet(
                map,
                context: context,
                immutable: immutable,
                isPublic: isPublic,
                conformances: conformances,
                configuration: configuration
            )
        } catch {
            switch error as? SelectionSetError {
            case .fragmentSpreadNeedsTypename(let fragmentSpread):
                throw SelectionSetError.selectionSetNeedsTypename(
                    field: responseKey,
                    fragmentSpread: fragmentSpread
                )
            case .none, .selectionSetNeedsTypename: throw error
            }
        }
        return nestedStruct
    }

    mutating func addSelectionSet(
        _ selectionSet: ResolvedSelectionSet,
        context: DocumentContext,
        payload: ResponseCase? = nil,
        immutable: Bool,
        isPublic: Bool,
        conformances: OrderedSet<String>,
        configuration: Configuration
    ) throws {
        let typePlan = SelectionSetTypePlan(
            selectionSet: selectionSet,
            conformances: conformances,
            markerKeys: payload?.markerKeys ?? []
        )
        var configuration = configuration
        configuration.output.typeNames.shadowed.formUnion(typePlan.declarations.map(\.name.unescaped))
        let types = configuration.output.typeNames
        let source = selectionSet
        var selectionSet = try selectionSet.withSwiftPropertyNames()
        if let typename = payload?.typename {
            selectionSet.removeValue(forKey: "__typename")
            addProperty(
                description: nil,
                deprecation: nil,
                isPublic: isPublic,
                isStatic: false,
                immutable: true,
                name: "__typename",
                value: .computed("\"\(typename)\"", type: types[.string])
            )
        }

        var hasNonnilTypenameField = false
        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, let condition):
                hasNonnilTypenameField = hasNonnilTypenameField || (responseKey == "__typename" && condition == .always)
                let conditionalField = condition == .always ? field : field.asOptional()
                addProperty(
                    description: field.description,
                    deprecation: field.deprecation,
                    isPublic: isPublic,
                    isStatic: false,
                    immutable: immutable || responseKey == "__typename",
                    name: responseKey,
                    value: .unassigned(
                        type: conditionalField.sourceTypeName(responseKey: responseKey, types: types).formatted(),
                        initialized: configuration.output.documents.memberwiseInitializer ?
                            .direct(defaultValue: nil) : nil
                    )
                )
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                if condition != .always {
                    addProperty(
                        description: nil,
                        deprecation: nil,
                        isPublic: false,
                        isStatic: false,
                        immutable: true,
                        name: membershipKey(name),
                        value: .unassigned(
                            type: types[.bool],
                            initialized: configuration.output.documents.memberwiseInitializer ? .direct(defaultValue: nil) : nil
                        )
                    )
                }
                guard case .fragmentSpread = selection else { continue }
                guard let target = context.fragments[name] else {
                    throw Codegen.Error(description: "Missing fragment \(name)")
                }
                let projection = FragmentProjectionBuilder(
                    configuration: configuration,
                    fragment: name,
                    encodable: configuration.output.documents.fragments.conformances.includesEncodable
                )
                let lines = try projection.build(
                    condition: condition,
                    target: target,
                    source: source,
                    typename: payload?.typename
                )
                addExtensionMember(lines, in: .projections)
            }
        }
        for (key, selection) in selectionSet where payload == nil || payload?.specializedFields.contains(key) == true {
            if let nested = try Self.nestedType(
                key,
                selection,
                context: context,
                immutable: immutable,
                isPublic: isPublic,
                conformances: conformances,
                configuration: configuration
            ) {
                addNestedType(nested)
            }
        }
        // Only wire fields belong in synthesized encoding. Membership flags also
        // depend on directives and are recomputed by the decoder.
        let preserveMarkers = configuration.output.documents.preservesMarkers(for: conformances)
        if preserveMarkers {
            for marker in typePlan.markerKeys {
                addProperty(
                    description: nil,
                    deprecation: nil,
                    isPublic: false,
                    isStatic: false,
                    immutable: true,
                    name: marker,
                    value: .unassigned(
                        type: types[.string] + "?",
                        initialized: configuration.output.documents.memberwiseInitializer ? .direct(defaultValue: nil) : nil
                    )
                )
            }
        }
        if conformances.includesEncodable, typePlan.hasFragments {
            let indent = configuration.output.indentation.string
            let keys = selectionSet.compactMap { key, selection -> String? in
                guard case .field = selection else { return nil }
                return key
            } + Array(typePlan.markerKeys)
            addExtensionMember(
                ["private enum CodingKeys: \(types[.codingKey]) {"] +
                    keys.map { indent + "case " + identifier($0) } + ["}"],
                in: .coding
            )
        }
        if conformances.includesDecodable, typePlan.hasFragments || ancestorTypenameFragment(in: selectionSet) != nil {
            try addDecodableInitializer(
                selectionSet,
                typePlan: typePlan,
                preserveMarkers: preserveMarkers,
                hasCodingKeys: conformances.includesEncodable && typePlan.hasFragments,
                hasNonnilTypenameField: hasNonnilTypenameField || payload?.typename != nil,
                concreteType: payload?.typename,
                configuration: configuration
            )
        }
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
        let currentTypenameFragment = ancestorTypenameFragment(in: selectionSet, levelsUp: 0)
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
        for key in typePlan.markerKeys {
            codingKeysEnum?.addCase(description: nil, deprecation: nil, name: key)
            if preserveMarkers {
                initializerBody.append("self.\(key) = try container.decodeIfPresent(\(types[.string]).self, forKey: .\(key))")
            }
        }
        var decodingTypes = types
        decodingTypes.shadowed.formUnion(selectionSet.keys)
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
                   ancestorTypenameFragment(in: nestedSelectionSet) != nil {
                    let parentTypename = currentTypenameFragment == nil ? "nil" :
                        (concreteType.map { "\"\($0)\"" } ?? "__typename")
                    assignment.append(
                        "try GraphQLResponseDecodingContext.withAncestorTypename(\(parentTypename)) { \(decode) }"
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
                "\(indentation)throw \(types[.decodingError]).dataCorrupted(\(types[.decodingError]).Context(",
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
                    "if \(flag), \(key) == nil { throw \(types[.decodingError]).dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: \"Missing required fields for ...\(name)\")) }"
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
        case .marker(let key): return "container.contains(.\(key))"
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

    private func ancestorTypenameFragment(
        in selectionSet: ResolvedSelectionSet,
        levelsUp: Int? = nil
    ) -> String? {
        for selection in selectionSet.values {
            switch selection {
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                if condition.dependsOnAncestorTypename(levelsUp: levelsUp) { return name }
            case .field(let field, _):
                guard let nestedSelectionSet = field.type.unwrappedMap() else { continue }
                let nextLevelsUp = levelsUp.map { $0 + 1 }
                if let name = ancestorTypenameFragment(in: nestedSelectionSet, levelsUp: nextLevelsUp) {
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
