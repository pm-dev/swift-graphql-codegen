/// Project merged fields into a named fragment or the common view of a response enum.
struct SelectionProjectionBuilder {
    private struct Expression {
        let source: String
        var isThrowing = false

        var attempted: String { (isThrowing ? "try " : "") + source }
    }

    private static let lineLimit = 100

    let configuration: Configuration
    let preserveMarkers: Bool

    let external: Bool

    private var fragmentScope: String?

    private var indent: String { configuration.output.indentation.string }

    init(configuration: Configuration, preserveMarkers: Bool, external: Bool = false) {
        self.configuration = configuration
        self.preserveMarkers = preserveMarkers
        self.external = external
    }

    func fragment(
        named name: String,
        flag: String?,
        target: ResolvedSelectionSet,
        source: ResolvedSelectionSet,
        sourceCase: ResponseCase?,
    ) throws -> [String] {
        let optional = flag != nil
        let access = configuration.output.documents.accessLevel == .public ? "public " : ""
        let type = configuration.output.typeNames.fragmentType(name)
        let key = SelectionSetTypePlan.fragmentPropertyName(for: name)
        var lines = ["\(access)var \(key): \(type)\(optional ? "?" : "") {"]
        if let flag {
            lines.append(indent + "guard \(flag) else { return nil }")
        }
        var scoped = self
        scoped.fragmentScope = name
        let value = try scoped.projectPayload(
            target,
            from: source,
            sourceCase: sourceCase,
            prefix: optional ? "self." : "",
            depth: 1,
        )
        if value.isThrowing {
            guard optional else {
                throw Codegen.Error(description: "Cannot guarantee required fields for ...\(name)")
            }
            let error = configuration.output.typeNames.shadowing(source.keys)[.decodingError]
            lines += [
                indent + "func required<T>(_ value: T?) throws -> T {",
                indent + indent +
                    "guard let value else { throw \(error).dataCorrupted(.init(codingPath: [], debugDescription: \"Missing field\")) }",
                indent + indent + "return value",
                indent + "}",
            ]
        }
        if !optional, !value.source.contains("\n"), lines[0].count + value.source.count + 3 <= Self.lineLimit {
            lines[0] += " " + value.source + " }"
        } else {
            let statement = optional ? (value.isThrowing ? "return try? " : "return ") : ""
            lines += (indent + statement + value.source).components(separatedBy: "\n")
            lines.append("}")
        }
        if target.hasDeprecatedFields { lines.insert(SwiftTypeBuilder.ignoreDeprecations, at: 0) }
        return lines
    }

    func commonField(_ key: String, target: ResolvedField, source: ResolvedField, optional: Bool) throws -> String {
        let projected = optional ? target.asOptional().type : target.type
        let result = try project(projected, from: source.type, value: "value." + identifier(key), depth: 2)
        guard !result.isThrowing else {
            throw Codegen.Error(description: "Cannot guarantee common selection for \(key)")
        }
        return result.source
    }

    private func projectPayload(
        _ target: ResolvedSelectionSet,
        from source: ResolvedSelectionSet,
        sourceCase: ResponseCase?,
        prefix: String,
        depth: Int,
    ) throws -> Expression {
        let cases = target.responseCases
        let payload = cases.first { $0.typename == sourceCase?.typename } ?? cases.last
        var fields = payload?.selection ?? target
        if payload?.typename != nil { fields.removeValue(forKey: "__typename") }
        let value = try construct(fields, from: source, prefix: prefix, depth: depth, payload: payload, sourceCase: sourceCase)
        guard let payload else { return value }
        return Expression(source: ".\(payload.caseName)(\(value.source))", isThrowing: value.isThrowing)
    }

    private func construct(
        _ target: ResolvedSelectionSet,
        from source: ResolvedSelectionSet,
        prefix: String,
        depth: Int,
        payload: ResponseCase?,
        sourceCase: ResponseCase?,
    ) throws -> Expression {
        let space = String(repeating: indent, count: depth)
        lazy var properties = SelectionProperties(source)
        let targetProperties = SelectionProperties(target)
        var arguments: [String] = []
        var isThrowing = false
        for (key, selection) in target {
            guard case .field(let field, let condition) = selection else { continue }
            // Swift accepts keywords as argument labels except for these two spellings.
            let label = key == "_" || key == "inout" ? identifier(key) : key
            guard condition != .never, case .field(let stored, let availability) = source[key] else {
                if condition != .always {
                    arguments.append("\(label): nil")
                    continue
                }
                throw Codegen.Error(description: "Missing response field '\(key)' in fragment projection")
            }
            let property = identifier(key)
            let input = prefix + property
            let output: String
            if availability != .always, condition == .always, !field.type.isOptional {
                isThrowing = true
                output = "required(\(input))"
            } else {
                output = input
            }
            let type = availability == .always || condition == .always ? field.type : field.asOptional().type
            let value = try project(type, from: stored.type, value: output, depth: depth + 1)
            isThrowing = isThrowing || value.isThrowing
            var argument = value.source
            if let fragmentScope, condition != .always {
                let path = fragmentScope + "." + key
                // A sibling may supply the value even when this fragment skipped it.
                guard let membership = source[path], membership.condition != .never else {
                    arguments.append("\(label): nil")
                    continue
                }
                if source.needsSelectionFlag(membership) {
                    let flag = properties.flagName(for: membership.condition, external: external)
                    argument = "\(prefix)\(flag) ? \(argument) : nil"
                }
            }
            arguments.append("\(label): \(argument)")
        }
        for flag in targetProperties.flags.values {
            let path = fragmentScope.map { $0 + "." + flag.key } ?? flag.key
            let value = switch source[path]?.condition {
            case .always: "true"
            case .never, nil: "false"
            case let selected?: prefix + properties.flagName(for: selected, external: external)
            }
            arguments.append("\(flag.name): \(value)")
        }
        if preserveMarkers {
            let plan = SelectionSetTypePlan(
                selectionSet: target,
                markerKeys: payload?.markerKeys ?? [],
            )
            for marker in plan.markerKeys {
                let value = sourceCase?.markerKeys.contains(marker) == false ? "nil" : prefix + marker
                arguments.append("\(marker): \(value)")
            }
        }
        let compact = ".init(" + arguments.joined(separator: ", ") + ")"
        if compact.count <= Self.lineLimit, !compact.contains("\n") {
            return Expression(source: compact, isThrowing: isThrowing)
        }
        return Expression(
            source: ".init(\n" + arguments.map { space + indent + $0 }.joined(separator: ",\n") + "\n" + space + ")",
            isThrowing: isThrowing,
        )
    }

    private func project(
        _ target: ResolvedFieldType,
        from source: ResolvedFieldType,
        value: String,
        depth: Int,
    ) throws -> Expression {
        guard target.unwrappedMap() != nil else { return Expression(source: value) }
        switch target {
        case .scalar: return Expression(source: value)
        case .map(let fields):
            guard let stored = source.unwrappedMap() else { throw Codegen.Error(description: "Missing nested selection") }
            let cases = stored.responseCases
            if cases.isEmpty {
                return try projectPayload(fields, from: stored, sourceCase: nil, prefix: value + ".", depth: depth)
            }
            let space = String(repeating: indent, count: depth)
            // Evaluate a potentially throwing field access under the projection's outer try.
            var lines = ["{ [selection = \(value)] in", space + indent + "switch selection {"]
            var isThrowing = false
            for payload in cases {
                let expression = try projectPayload(
                    fields,
                    from: payload.selection,
                    sourceCase: payload,
                    prefix: "item\(depth).",
                    depth: depth + 2,
                )
                lines.append(space + indent + "case .\(payload.caseName)(let item\(depth)):")
                lines.append(space + indent + indent + "return " + expression.attempted)
                isThrowing = isThrowing || expression.isThrowing
            }
            return Expression(
                source: (lines + [space + indent + "}", space + "}()"]).joined(separator: "\n"),
                isThrowing: isThrowing,
            )
        case .list(let inner), .optional(let inner):
            let space = String(repeating: indent, count: depth)
            let mapped = try project(inner, from: source, value: "$0", depth: depth + 1)
            let parameters = mapped.source.contains("$0") ? "" : " _ in"
            let compact = "\(value).map {\(parameters) \(mapped.attempted) }"
            if compact.count <= Self.lineLimit, !compact.contains("\n") {
                return Expression(source: compact, isThrowing: mapped.isThrowing)
            }
            return Expression(
                source: "\(value).map {\(parameters)\n\(space)\(indent)\(mapped.attempted)\n\(space)}",
                isThrowing: mapped.isThrowing,
            )
        }
    }
}

extension ResolvedFieldType {
    var isOptional: Bool {
        if case .optional = self { return true }
        return false
    }
}

extension ResolvedSelectionSet {
    var hasDeprecatedFields: Bool {
        values.contains { selection in
            guard case .field(let field, _) = selection else { return false }
            return field.hasDeprecatedFields
        }
    }
}

extension ResolvedField {
    var hasDeprecatedFields: Bool {
        deprecation != nil || type.unwrappedMap()?.hasDeprecatedFields == true
    }
}
