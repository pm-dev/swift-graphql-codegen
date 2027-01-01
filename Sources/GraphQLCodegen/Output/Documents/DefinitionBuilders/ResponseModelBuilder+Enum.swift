extension ResponseModelBuilder {
    private var access: String { isPublic ? "public " : "" }
    private var indent: String { configuration.output.indentation.string }
    private var types: SwiftTypeNames { configuration.output.typeNames }

    func buildEnum(
        name: String,
        description: String?,
        selection: ResolvedSelectionSet,
        needsAlias: Bool,
    ) throws -> SwiftTypeBuilder {
        let cases = selection.responseCases
        var builder = SwiftTypeBuilder(
            description: description,
            isPublic: isPublic,
            type: "enum",
            name: name,
            conformances: conformances.map(types.conformance),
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
            try model.addSelectionSet(payload.selection, payload: (parent, payload), using: self)
            builder.addNestedType(model.builder)
        }
        let projection = SelectionProjectionBuilder(
            configuration: configuration,
            preserveMarkers: conformances.includesEncodable,
        )
        for (key, item) in selection {
            let member: String
            let target: ResolvedFieldType?
            switch item {
            case .membership: continue
            case .fragmentSpread(let name, _):
                let matching = cases.filter { $0.selection[key] != nil }
                guard !matching.isEmpty else { continue }
                let fragment = try context.fragment(named: name)
                builder.addEmptyLine()
                let optional = cases.contains { $0.selection[key]?.condition != .always }
                builder.addLine("\(access)\(fragment.method(optional: optional)) {")
                member = "fragment(.\(fragment.keyCase))"
                if matching.count == 1, let payload = matching.first {
                    builder.addLine(indent + "guard case .\(payload.caseName)(let value) = self else { return nil }")
                    builder.addLine(indent + "return value.\(member)")
                    builder.addLine("}")
                    continue
                }
                target = nil
            case .field(let original, _):
                guard case .field(let field, let condition) = common[key] else { continue }
                if let nested = field.type.unwrappedMap() {
                    let typeName = SwiftTypeIdentifier(capitalizing: key).source
                    let nestedType = try build(name: typeName, selection: nested)
                    builder.addNestedType(nestedType)
                }
                let direct = common[directFieldPath(key)]?.condition
                guard !field.isMasked || direct != nil else { continue }
                member = identifier(key)
                let selected = field.type.optional(if: (direct ?? condition) != .always)
                let type = selected.sourceTypeName(responseKey: key, types: types).formatted()
                target = field.type
                builder.addEmptyLine()
                if let description = field.description, !description.isEmpty { builder.addComment(description) }
                if let deprecation = field.deprecation { builder.addDeprecation(deprecation.reason) }
                if original.hasDeprecatedFields { builder.addLine(SwiftTypeBuilder.ignoreDeprecations) }
                builder.addLine("\(access)var \(member): \(type) {")
            }
            builder.addLine(indent + "switch self {")
            for payload in cases {
                let pattern = indent + "case .\(payload.caseName)"
                guard let stored = payload.selection[key] else {
                    builder.addLine(pattern + ": nil")
                    continue
                }
                if let target,
                   payload.specializedFields.contains(key),
                   case .field(let field, let condition) = stored {
                    let selected = payload.selection[directFieldPath(key)]?.condition ?? condition
                    let expression = try projection.commonField(
                        key,
                        target: target.optional(if: selected != .always),
                        source: field.type,
                    )
                    let binding = projection.payloadBinding("value", in: expression)
                    builder.addLine("\(pattern)\(binding):")
                    let body = indent + indent + expression
                    for line in body.split(separator: "\n") {
                        builder.addLine(String(line))
                    }
                } else {
                    builder.addLine(pattern + "(let value): value.\(member)")
                }
            }
            builder.addLine(indent + "}")
            builder.addLine("}")
        }
        addCoding(to: &builder, selection: selection)
        return builder
    }

    private func addCoding(to builder: inout SwiftTypeBuilder, selection: ResolvedSelectionSet) {
        let cases = selection.responseCases
        // A conditional spread can be the only selection of the discriminator.
        let condition = selection["__typename"]?.condition ?? .always
        let markers = Set(condition.markerKeys()).sorted()
        let codingKeys = ["__typename"] + markers
        let keyNames = codingKeys.joined(separator: ", ")
        builder.addExtensionMember(["private enum CodingKeys: \(types[.codingKey]) { case \(keyNames) }"])
        let decodingTypes = types.shadowing(selection.keys)
        var lines = ["\(access)init(from decoder: \(types[.decoder])) throws {"]
        lines.append(indent + "let container = try decoder.container(keyedBy: CodingKeys.self)")
        let variables = SelectionCondition.decodeDirectiveVariables(condition.directiveVariableNames)
        lines += variables.map { indent + $0 }
        let decode = "try container.decode(\(decodingTypes[.string]).self, forKey: .__typename)"
        lines.append(indent + "switch \(condition.selecting(decode)) {")
        for payload in cases {
            let pattern = payload.typename.map { "case \"\($0)\"" } ?? "default"
            lines.append(indent + "\(pattern): self = .\(payload.caseName)(try .init(from: decoder))")
        }
        lines.append(indent + "}")
        builder.addExtensionMember(lines + ["}"])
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
