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
        for (key, item) in selection {
            switch item {
            case .membership: continue
            case .fragmentSpread(let name, _):
                let conditions = cases.map { $0.selection[key]?.condition }
                guard conditions.contains(where: { $0 != nil }) else { continue }
                let property = try SelectionSetTypePlan.reserveFragmentProperty(for: name, in: &propertyNames)
                let type = types.fragmentType(name) + (conditions.contains { $0 != .always } ? "?" : "")
                let paths = cases.map { $0.selection[key] == nil ? "{ _ in nil }" : "\\." + property }
                builder.addExtensionMember(
                    ["\(access)var \(property): \(type) { __get(\(paths.joined(separator: ", "))) }"],
                    in: .projections
                )
            case .field(let original, _):
                guard let shared = common[key],
                      case .field(let field, _) = shared,
                      cases.allSatisfy({ $0.selection[key] != nil }) else { continue }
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
                let property = identifier(key)
                let optional = cases.contains { $0.selection[key]?.condition != .always }
                let type = (optional ? field.asOptional() : field).sourceTypeName(responseKey: key, types: types).formatted()
                builder.addEmptyLine()
                if let description = field.description, !description.isEmpty { builder.addComment(description) }
                if let deprecation = field.deprecation { builder.addDeprecation(deprecation.reason) }
                let declaration = "\(access)var \(property): \(type) {"
                if cases.contains(where: { $0.specializedFields.contains(key) }) {
                    if original.hasDeprecatedFields { builder.addLine(SwiftTypeBuilder.ignoreDeprecations) }
                    builder.addLine(declaration)
                    try addProjection(key, target: field, cases: cases, to: &builder)
                    builder.addLine("}")
                } else {
                    let paths = cases.map { _ in "\\." + property }.joined(separator: ", ")
                    builder.addLine("\(declaration) __get(\(paths)) }")
                }
            }
        }
        addGetter(to: &builder, cases: cases)
        addCoding(to: &builder, cases: cases)
        return builder
    }

    private func addProjection(
        _ key: String,
        target: ResolvedField,
        cases: [ResponseCase],
        to builder: inout SwiftTypeBuilder
    ) throws {
        let projection = FragmentProjectionBuilder(
            configuration: configuration,
            fragment: nil,
            encodable: configuration.output.documents.preservesMarkers(for: conformances)
        )
        builder.addLine(indent + "switch self {")
        for payload in cases {
            guard case .field(let field, let condition) = payload.selection[key] else { continue }
            builder.addLine(indent + "case .\(payload.caseName)(let value):")
            let expression = payload.specializedFields.contains(key)
                ? try projection.commonField(key, target: target, source: field, optional: condition != .always)
                : "value." + identifier(key)
            for line in (indent + indent + expression).split(separator: "\n") { builder.addLine(String(line)) }
        }
        builder.addLine(indent + "}")
    }

    private func addGetter(to builder: inout SwiftTypeBuilder, cases: [ResponseCase]) {
        let parameters = cases.map { "_ get\($0.typeName): (\(identifier($0.typeName))) -> __Value" }
        var lines = ["private func __get<__Value>(\(parameters.joined(separator: ", "))) -> __Value {", indent + "switch self {"]
        for payload in cases {
            lines.append(indent + "case .\(payload.caseName)(let value): get\(payload.typeName)(value)")
        }
        builder.addExtensionMember(lines + [indent + "}", "}"], in: .access)
    }

    private func addCoding(to builder: inout SwiftTypeBuilder, cases: [ResponseCase]) {
        guard conformances.includesDecodable || conformances.includesEncodable else { return }
        builder.addExtensionMember(["private enum CodingKeys: \(types[.codingKey]) { case __typename }"], in: .coding)
        if conformances.includesDecodable {
            // The discriminator itself may be inside a skipped spread on a shared object.
            let method = selection["__typename"]?.condition == .always ? "decode" : "decodeIfPresent"
            var lines = [
                "\(access)init(from decoder: \(types[.decoder])) throws {",
                indent + "let container = try decoder.container(keyedBy: CodingKeys.self)",
                indent + "switch try container.\(method)(\(types[.string]).self, forKey: .__typename) {",
            ]
            for payload in cases {
                let pattern = payload.typename.map { "case \"\($0)\"" } ?? "default"
                lines.append(indent + "\(pattern): self = .\(payload.caseName)(try .init(from: decoder))")
            }
            builder.addExtensionMember(lines + [indent + "}", "}"], in: .coding)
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
            builder.addExtensionMember(lines + [indent + "}", "}"], in: .coding)
        }
    }
}
