extension ResponseModelBuilder {
    private var access: String { isPublic ? "public " : "" }
    private var indent: String { configuration.output.indentation.string }
    private var types: SwiftTypeNames { configuration.output.typeNames }

    func buildEnum(
        name: String,
        description: String?,
        selection: ResolvedSelectionSet,
        needsAlias: Bool
    ) throws -> SwiftTypeBuilder {
        let cases = selection.responseCases
        var builder = SwiftTypeBuilder(
            description: description,
            isPublic: isPublic,
            type: "enum",
            name: name,
            conformances: conformances.map(types.conformance)
        )
        var parent = name
        if needsAlias {
            // A nested type can hide the enum's name inside every payload.
            parent = SwiftTypeNames.availableAlias("__Selection", avoiding: types.isShadowed)
            builder.addLine("\(access)typealias \(parent) = Self")
        }
        let common = selection.commonSelection
        for payload in cases {
            builder.addLine("case \(payload.caseName)(\(identifier(payload.typeName)))")
            var model = makeStruct(name: payload.typeName)
            for (key, item) in payload.selection where !payload.specializedFields.contains(key) {
                guard case .field(let field, _) = item, field.type.unwrappedMap() != nil else { continue }
                let type = SwiftTypeIdentifier(capitalizing: key)
                model.addTypealias(type.source, for: "\(parent).\(type.source)")
            }
            try model.addSelectionSet(payload.selection, payload: payload, using: self)
            builder.addNestedType(model.builder)
        }
        var propertyNames = Set(cases.lazy.flatMap { $0.selection.keys })
        let projection = SelectionProjectionBuilder(
            configuration: configuration,
            preserveMarkers: configuration.output.documents.preservesMarkers(for: conformances)
        )
        for (key, item) in selection {
            let matching = cases.filter { $0.selection[key] != nil }
            let property: String
            let type: String
            let target: ResolvedField?
            switch item {
            case .membership: continue
            case .fragmentSpread(let name, _):
                guard !matching.isEmpty else { continue }
                property = try SelectionSetTypePlan.reserveFragmentProperty(for: name, in: &propertyNames)
                type = types.fragmentType(name) + (cases.contains { $0.selection[key]?.condition != .always } ? "?" : "")
                target = nil
                builder.addEmptyLine()
            case .field(let original, _):
                guard let shared = common[key], case .field(let field, let condition) = shared else { continue }
                if let nested = try nestedType(key, shared) {
                    builder.addNestedType(nested)
                }
                property = identifier(key)
                let selected = condition == .always ? field : field.asOptional()
                type = selected.sourceTypeName(responseKey: key, types: types).formatted()
                target = field
                builder.addEmptyLine()
                if let description = field.description, !description.isEmpty { builder.addComment(description) }
                if let deprecation = field.deprecation { builder.addDeprecation(deprecation.reason) }
                if original.hasDeprecatedFields { builder.addLine(SwiftTypeBuilder.ignoreDeprecations) }
            }
            builder.addLine("\(access)var \(property): \(type) {")
            if matching.count == 1, let payload = matching.first {
                builder.addLine(indent + "guard case .\(payload.caseName)(let value) = self else { return nil }")
                builder.addLine(indent + "return value.\(property)")
            } else {
                builder.addLine(indent + "switch self {")
                for payload in cases {
                    let pattern = indent + "case .\(payload.caseName)"
                    guard let stored = payload.selection[key] else {
                        builder.addLine(pattern + ": nil")
                        continue
                    }
                    if let target, payload.specializedFields.contains(key), case .field(let field, let condition) = stored {
                        let expression = try projection.commonField(
                            key,
                            target: target,
                            source: field,
                            optional: condition != .always
                        )
                        builder.addLine(pattern + "(let value):")
                        for line in (indent + indent + expression).split(separator: "\n") { builder.addLine(String(line)) }
                    } else {
                        builder.addLine(pattern + "(let value): value.\(property)")
                    }
                }
                builder.addLine(indent + "}")
            }
            builder.addLine("}")
        }
        addCoding(to: &builder, selection: selection)
        return builder
    }

    private func addCoding(to builder: inout SwiftTypeBuilder, selection: ResolvedSelectionSet) {
        let cases = selection.responseCases
        guard conformances.includesDecodable || conformances.includesEncodable else { return }
        // A conditional spread can be the only selection of the discriminator.
        let condition = selection["__typename"]?.condition ?? .always
        let keys = (["__typename"] + Set(condition.markerKeys()).sorted()).joined(separator: ", ")
        builder.addExtensionMember(["private enum CodingKeys: \(types[.codingKey]) { case \(keys) }"])
        if conformances.includesDecodable {
            let decodingTypes = types.shadowing(selection.keys)
            var lines = [
                "\(access)init(from decoder: \(types[.decoder])) throws {",
                indent + "let container = try decoder.container(keyedBy: CodingKeys.self)",
            ]
            if condition.dependsOnDirectiveVariables {
                let guardLines = SelectionCondition.decodingContextGuard(
                    error: decodingTypes[.decodingError],
                    indentation: indent
                )
                lines += guardLines.map { indent + $0 }
            }
            let decode = "try container.decode(\(decodingTypes[.string]).self, forKey: .__typename)"
            lines.append(indent + "switch \(condition.selecting(decode)) {")
            for payload in cases {
                let pattern = payload.typename.map { "case \"\($0)\"" } ?? "default"
                lines.append(indent + "\(pattern): self = .\(payload.caseName)(try .init(from: decoder))")
            }
            builder.addExtensionMember(lines + [indent + "}", "}"])
        }
        if conformances.includesEncodable {
            var lines = ["\(access)func encode(to encoder: \(types[.encoder])) throws {", indent + "switch self {"]
            for payload in cases {
                lines.append(indent + "case .\(payload.caseName)(let value):")
                if payload.typename != nil {
                    lines += [
                        indent + indent + "var container = encoder.container(keyedBy: CodingKeys.self)",
                        indent + indent + "try container.encode(value.__typename, forKey: .__typename)",
                    ]
                }
                lines.append(indent + indent + "try value.encode(to: encoder)")
            }
            builder.addExtensionMember(lines + [indent + "}", "}"])
        }
    }
}
