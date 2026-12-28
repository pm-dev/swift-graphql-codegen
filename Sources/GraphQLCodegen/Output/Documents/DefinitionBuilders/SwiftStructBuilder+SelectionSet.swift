extension SwiftStructBuilder {
    mutating func addSelectionSet(
        _ selectionSet: ResolvedSelectionSet,
        payload: (parent: String, model: ResponseCase)? = nil,
        using models: ResponseModelBuilder,
    ) throws {
        let encodable = models.conformances.includesEncodable
        let isPublic = models.isPublic
        let properties = SelectionProperties(selectionSet, payload: payload?.model, preserveMarkers: encodable) {
            models.externalProjectionFile(for: $0) != nil
        }
        let typePlan = SelectionSetTypePlan(selectionSet: selectionSet)
        var models = models
        models.configuration.output.typeNames.nested.formUnion(typePlan.names)
        let configuration = models.configuration
        let types = configuration.output.typeNames
        for nested in typePlan.nestedTypes {
            let name = nested.name.source
            if let payload, !payload.model.specializedFields.contains(nested.responseKey) {
                addTypealias(name, for: "\(payload.parent).\(name)")
            } else {
                addNestedType(try models.build(name: name, selection: nested.selection))
            }
        }

        var selectionSet = properties.selection
        var projections: [[String]] = []
        if let typename = properties.typename {
            selectionSet.removeValue(forKey: "__typename")
            let access = isPublic ? "public " : ""
            projections.append(["\(access)var __typename: \(types[.string]) { \"\(typename)\" }"])
        }

        for (responseKey, selection) in selectionSet {
            switch selection {
            case .field(let field, let condition):
                let storageType = field.type.optional(if: condition != .always)
                let type = storageType.sourceTypeName(responseKey: responseKey, types: types).formatted()
                let value: PropertyValue
                if let mask = properties.masks[responseKey] {
                    addStorageProperty(mask.storage, type: type, isFileprivate: true)
                    let storage = identifier(mask.storage)
                    if mask.needsReader {
                        projections.append(["var \(mask.reader): \(type) { \(storage) }"])
                    }
                    // A fragment may supply the merged value even when the direct selection was skipped.
                    guard let direct = properties.selection[directFieldPath(responseKey)]?.condition else { continue }
                    let projected = storageType.optional(if: direct != .always)
                    let expression = switch direct {
                    case .always: storage
                    case .never: "nil"
                    default: "\(properties.flagName(for: direct)) ? \(storage) : nil"
                    }
                    let projectedType = projected.sourceTypeName(responseKey: responseKey, types: types).formatted()
                    value = .computed(expression, type: projectedType)
                } else {
                    value = .unassigned(type: type)
                }
                addProperty(
                    description: field.description,
                    deprecation: field.deprecation,
                    isStatic: false,
                    name: responseKey,
                    value: value,
                    separated: field.description?.isEmpty == false || field.deprecation != nil,
                )
            case .membership: continue
            case .fragmentSpread(let name, let condition):
                let fragment = try models.context.fragment(named: name)
                if condition == .never {
                    let access = isPublic ? "public " : ""
                    projections.append(["\(access)\(fragment.skippedMethod)"])
                    continue
                }
                let destination = models.externalProjectionFile(for: name)
                let projection = SelectionProjectionBuilder(
                    configuration: configuration,
                    preserveMarkers: encodable,
                    external: destination != nil,
                )
                let lines = try projection.fragment(fragment, condition: condition, source: properties)
                if let destination {
                    addExtensionMember(lines, in: destination)
                } else {
                    projections.append(lines)
                }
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
            for marker in properties.markerKeys {
                addStorageProperty(marker, type: types[.string] + "?")
            }
        }
        addProjections(projections)
        var hasAliases = false
        let keys = selectionSet.compactMap { key, selection -> String? in
            guard case .field = selection else { return nil }
            if let storage = properties.masks[key]?.storage, storage != key {
                hasAliases = true
                return "\(storage) = \"\(key)\""
            }
            return identifier(key)
        } + Array(properties.markerKeys)
        // The enum already checked its payload. Even an empty standalone selection must decode an object.
        let needsDecoder = (keys.isEmpty && payload == nil) || !properties.flags.isEmpty || selectionSet.values.contains {
            guard case .field(let field, let condition) = $0 else { return false }
            return condition != .always || needsAncestorContext(field)
        }
        guard needsDecoder || hasAliases else { return }
        let indent = configuration.output.indentation.string
        let rawType = hasAliases ? types[.string] + ", " : ""
        addExtensionMember(
            ["private enum CodingKeys: \(rawType)\(types[.codingKey]) {"] +
                keys.map { indent + "case " + $0 } + ["}"],
        )
        guard needsDecoder else { return }
        addDecodableInitializer(
            selectionSet,
            properties: properties,
            preserveMarkers: encodable,
            configuration: configuration,
        )
    }

    private mutating func addDecodableInitializer(
        _ selectionSet: ResolvedSelectionSet,
        properties: SelectionProperties,
        preserveMarkers: Bool,
        configuration: Configuration,
    ) {
        let types = configuration.output.typeNames
        let readsField = selectionSet.values.contains {
            if case .field(_, let condition) = $0 { return condition != .never }
            return false
        }
        let binding = readsField || !properties.markerKeys.isEmpty ? "let container" : "_"
        var initializerBody = ["\(binding) = try decoder.container(keyedBy: \(SwiftTypeIdentifier.codingKeys.source).self)"]
        let decodingTypes = types.shadowing(properties.names)
        if preserveMarkers {
            for key in properties.markerKeys {
                initializerBody
                    .append("self.\(key) = try container.decodeIfPresent(\(decodingTypes[.string]).self, forKey: .\(key))")
            }
        }
        let variables = Set(selectionSet.values.flatMap { $0.condition.directiveVariableNames })
        initializerBody += SelectionCondition.decodeDirectiveVariables(variables)
        // Response cases have resolved local type checks before any flag is evaluated.
        for (condition, flag) in properties.flags {
            initializerBody.append("self.\(flag.name) = \(condition.decodingSource())")
        }
        let propertyNames = Set(properties.names.map(identifier))
        for (responseKey, selection) in selectionSet {
            guard case .field(let field, let condition) = selection else { continue }
            let property = identifier(properties.masks[responseKey]?.storage ?? responseKey)
            if condition == .never {
                initializerBody.append("self.\(property) = nil")
                continue
            }
            let type = field.type.sourceTypeName(responseKey: responseKey, types: decodingTypes)
            var typeName = type.required.formatted()
            if propertyNames.contains(type.namedType) {
                // Resolve the type outside the expression where a property can hide it.
                var alias = "__Decoded_\(responseKey)"
                while decodingTypes.isShadowed(alias) { alias = "_" + alias }
                initializerBody.append("typealias \(alias) = \(typeName)")
                typeName = alias
            }
            let method = field.type.isOptional ? "decodeIfPresent" : "decode"
            var decode = "try container.\(method)(\(typeName).self, forKey: .\(property))"
            if needsAncestorContext(field) {
                let keys = properties.markerKeys.isEmpty ? "[]" : "container.allKeys.map { $0.stringValue }"
                decode = "try decoder.withGraphQLAncestorKeys(\(keys)) { \(decode) }"
            }
            let selected = condition.selecting(decode, using: properties)
            initializerBody.append("self.\(property) = \(selected)")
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
