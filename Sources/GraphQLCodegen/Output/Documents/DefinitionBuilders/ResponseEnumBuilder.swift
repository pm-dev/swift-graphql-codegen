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
        let projections = commonProjectionNames(for: cases)
        for payload in cases {
            builder.addLine("case \(payload.caseName)(\(identifier(payload.typeName)))")
            var model = SwiftStructBuilder(
                description: nil,
                isPublic: isPublic,
                name: payload.typeName,
                conformances: conformances.map(types.conformance)
            )
            for (key, item) in payload.selection {
                guard case .field(let field, _) = item, field.type.unwrappedMap() != nil else { continue }
                let type = SwiftTypeIdentifier(capitalizing: key)
                let shared = "\(parent).\(type.source)"
                guard let names = projections[key], case .field(let common, _) = selection[key] else {
                    model.addTypealias(type.source, for: shared)
                    continue
                }
                // Extensions on a nested payload cannot refer to its parent's
                // sibling types by their unqualified names.
                model.addTypealias(names.type, for: shared, filePrivate: true)
                let projection = FragmentProjectionBuilder(
                    configuration: configuration,
                    fragment: nil,
                    encodable: configuration.output.documents.preservesMarkers(for: conformances)
                )
                let lines = try projection.commonProperty(
                    key: key,
                    property: names.property,
                    type: names.type,
                    target: common,
                    source: field,
                    optional: item.condition != .always
                )
                model.addExtensionMember(lines, in: .projections)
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
            if let nested = try SwiftStructBuilder.nestedType(
                key,
                item,
                context: context,
                immutable: immutable,
                isPublic: isPublic,
                conformances: conformances,
                configuration: configuration
            ) {
                builder.addNestedType(nested)
            }
            let conditions = cases.map { $0.selection[key]?.condition }
            guard conditions.contains(where: { $0 != nil }) else { continue }
            let optional = conditions.contains { $0 != .always }
            let property: String
            let type: String
            switch item {
            case .membership: continue
            case .field(let field, _):
                property = identifier(key)
                type = (optional ? field.asOptional() : field).sourceTypeName(responseKey: key, types: types).formatted()
            case .fragmentSpread(let name, _):
                property = try SelectionSetTypePlan.reserveFragmentProperty(for: name, in: &propertyNames)
                type = types.fragmentType(name) + (optional ? "?" : "")
            }
            let paths = cases.map { payload in
                guard payload.selection[key] != nil else { return "{ _ in nil }" }
                return "\\." + (projections[key]?.property ?? property)
            }.joined(separator: ", ")
            let declaration = "\(access)var \(property): \(type) {"
            let getter = "__get(\(paths))"
            switch item {
            case .membership: continue
            case .fragmentSpread:
                builder.addExtensionMember(["\(declaration) \(getter) }"], in: .projections)
            case .field(let field, _):
                builder.addEmptyLine()
                if let description = field.description, !description.isEmpty { builder.addComment(description) }
                if let deprecation = field.deprecation { builder.addDeprecation(deprecation.reason) }
                builder.addLine("\(declaration) \(getter) }")
            }
        }
        addGetter(to: &builder, cases: cases)
        addCoding(to: &builder, cases: cases)
        return builder
    }

    private func commonProjectionNames(for cases: [ResponseCase]) -> [String: (property: String, type: String)] {
        guard let specialized = cases.first?.specializedFields, !specialized.isEmpty else { return [:] }
        var reserved = types.shadowed.union(selection.keys)
        reserved.formUnion(types.fragmentAliases.values)
        for payload in cases { reserved.formUnion(payload.markerKeys) }
        for item in selection.values {
            switch item {
            case .field: continue
            case .fragmentSpread(let name, _):
                reserved.insert(SelectionSetTypePlan.fragmentPropertyName(for: name))
                reserved.insert(membershipKey(name))
            case .membership(let name, _):
                reserved.insert(membershipKey(name))
            }
        }
        func allocate(_ preferred: String) -> String {
            let name = SwiftTypeNames.availableAlias(preferred, avoiding: reserved)
            reserved.insert(name)
            return name
        }
        var result: [String: (property: String, type: String)] = [:]
        for key in selection.keys where specialized.contains(key) {
            result[key] = (allocate("__" + key), allocate("__Common" + key.capitalizedFirst))
        }
        return result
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
