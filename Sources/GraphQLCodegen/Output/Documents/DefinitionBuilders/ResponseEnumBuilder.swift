import OrderedCollections

struct ResponseEnumBuilder {
    let selection: ResolvedSelectionSet
    let context: DocumentContext
    let immutable: Bool
    let isPublic: Bool
    let conformances: OrderedSet<String>
    var configuration: Configuration

    private var access: String { isPublic ? "public " : "" }
    private var indent: String { configuration.output.indentation.string }
    private var types: SwiftTypeNames { configuration.output.typeNames }

    func build(name: String) throws -> SwiftTypeBuilder {
        let cases = selection.responseCases
        let plan = SelectionSetTypePlan(selectionSet: selection, conformances: conformances)
        let nestedNames = cases.map(\.typeName) + plan.declarations.map(\.name.unescaped)
        var scoped = self
        scoped.configuration.output.typeNames.shadowed.formUnion(nestedNames)
        let shadowsEnum = nestedNames.contains { identifier($0) == name }
        let needsAlias = shadowsEnum && plan.fields.contains { $0.type.unwrappedMap() != nil }
        return try scoped.build(name: name, cases: cases, needsAlias: needsAlias)
    }

    private func build(name: String, cases: [ResponseCase], needsAlias: Bool) throws -> SwiftTypeBuilder {
        var builder = SwiftTypeBuilder(
            description: nil,
            isPublic: isPublic,
            type: "enum",
            name: name,
            conformances: conformances.map(types.conformance)
        )
        var parent = name
        if needsAlias {
            // A nested type can hide the enum's name inside every payload.
            parent = SwiftTypeNames.availableAlias("__Selection", avoiding: types.shadowed)
            builder.addLine("\(access)typealias \(parent) = Self")
        }
        // The fallback contains only fields selected without a concrete type condition.
        guard let common = cases.last?.selection else { return builder }
        for payload in cases {
            builder.addLine("case \(payload.caseName)(\(identifier(payload.typeName)))")
            var model = SwiftStructBuilder(
                description: nil,
                isPublic: isPublic,
                name: payload.typeName,
                conformances: conformances.map(types.conformance)
            )
            for (key, item) in payload.selection where !payload.specializedFields.contains(key) {
                guard case .field(let field, _) = item, field.type.unwrappedMap() != nil else { continue }
                let type = SwiftTypeIdentifier(capitalizing: key)
                model.addTypealias(type.source, for: "\(parent).\(type.source)")
            }
            try model.addSelectionSet(
                payload.selection,
                context: context,
                payload: payload,
                immutable: immutable,
                isPublic: isPublic,
                conformances: conformances,
                configuration: configuration
            )
            builder.addNestedType(model)
        }
        var propertyNames = Set(cases.lazy.flatMap { $0.selection.keys })
        let projection = FragmentProjectionBuilder(
            configuration: configuration,
            fragment: nil,
            encodable: configuration.output.documents.preservesMarkers(for: conformances)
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
                guard let shared = common[key],
                      case .field(let field, let condition) = shared,
                      matching.count == cases.count else { continue }
                if let nested = try SwiftStructBuilder.nestedType(
                    key,
                    shared,
                    context: context,
                    immutable: immutable,
                    isPublic: isPublic,
                    conformances: conformances,
                    configuration: configuration
                ) {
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
        addCoding(to: &builder, cases: cases)
        return builder
    }

    private func addCoding(to builder: inout SwiftTypeBuilder, cases: [ResponseCase]) {
        guard conformances.includesDecodable || conformances.includesEncodable else { return }
        builder.addExtensionMember(["private enum CodingKeys: \(types[.codingKey]) { case __typename }"])
        if conformances.includesDecodable {
            // The discriminator itself may be inside a skipped spread on a shared object.
            let method = selection["__typename"]?.condition == .always ? "decode" : "decodeIfPresent"
            var lines = [
                "\(access)init(from decoder: \(types[.decoder])) throws {",
                indent + "let container = try decoder.container(keyedBy: CodingKeys.self)",
                indent + "let typename = try container.\(method)(\(types[.string]).self, forKey: .__typename)",
                indent + "switch typename {",
            ]
            for payload in cases {
                let pattern = payload.typename.map { "case \"\($0)\"" } ?? "default"
                let value = payload.typename == nil && payload.selection.count == 1 && payload.markerKeys.isEmpty
                    ? ".init(__typename: typename)" : "try .init(from: decoder)"
                lines.append(indent + "\(pattern): self = .\(payload.caseName)(\(value))")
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
