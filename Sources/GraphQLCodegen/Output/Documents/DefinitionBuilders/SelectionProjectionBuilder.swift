func membershipKey(_ fragment: String) -> String {
    guard fragment.contains(".") else { return "__has" + fragment.capitalizedFirst }
    return "__path" + fragment.split(separator: ".", omittingEmptySubsequences: false).map { "\($0.count)_\($0)" }.joined()
}

/// Project merged fields into a named fragment or the common view of a response enum.
struct SelectionProjectionBuilder {
    private struct Expression {
        let source: String
        var checks: [String] = []

        var condition: String { checks.joined(separator: " && ") }
    }

    private static let lineLimit = 100

    let configuration: Configuration
    let preserveMarkers: Bool

    private var fragmentScope: String?

    private var indent: String { configuration.output.indentation.string }

    init(configuration: Configuration, preserveMarkers: Bool) {
        self.configuration = configuration
        self.preserveMarkers = preserveMarkers
    }

    func fragment(
        named name: String,
        condition: SelectionCondition,
        target: ResolvedSelectionSet,
        source: ResolvedSelectionSet,
        sourceCase: ResponseCase?
    ) throws -> [String] {
        let optional = condition != .always
        let access = configuration.output.documents.accessLevel == .public ? "public " : ""
        let type = configuration.output.typeNames.fragmentType(name)
        let key = SelectionSetTypePlan.fragmentPropertyName(for: name)
        var lines = ["\(access)var \(key): \(type)\(optional ? "?" : "") {"]
        if optional { lines.append(indent + "guard \(membershipKey(name)) else { return nil }") }
        var scoped = self
        scoped.fragmentScope = name
        let value = try scoped.projectPayload(
            target,
            from: source,
            sourceCase: sourceCase,
            prefix: optional ? "self." : "",
            depth: 1
        )
        if !value.checks.isEmpty, !optional {
            throw Codegen.Error(description: "Cannot guarantee required fields for ...\(name)")
        }
        for check in value.checks {
            lines += (indent + "guard " + check + " else { return nil }").components(separatedBy: "\n")
        }
        if !optional, !value.source.contains("\n"), lines[0].count + value.source.count + 3 <= Self.lineLimit {
            lines[0] += " " + value.source + " }"
        } else {
            let statement = optional ? "return " : ""
            lines += (indent + statement + value.source).components(separatedBy: "\n")
            lines.append("}")
        }
        if target.hasDeprecatedFields { lines.insert(SwiftTypeBuilder.ignoreDeprecations, at: 0) }
        return lines
    }

    func commonField(_ key: String, target: ResolvedField, source: ResolvedField, optional: Bool) throws -> String {
        let projected = optional ? target.asOptional().type : target.type
        let result = try project(projected, from: source.type, value: "value." + identifier(key), depth: 2)
        guard result.checks.isEmpty else {
            throw Codegen.Error(description: "Cannot guarantee common selection for \(key)")
        }
        return result.source
    }

    private func projectPayload(
        _ target: ResolvedSelectionSet,
        from source: ResolvedSelectionSet,
        sourceCase: ResponseCase?,
        prefix: String,
        depth: Int
    ) throws -> Expression {
        let cases = target.responseCases
        let payload = cases.first { $0.typename == sourceCase?.typename } ?? cases.last
        var fields = payload?.selection ?? target
        if payload?.typename != nil { fields.removeValue(forKey: "__typename") }
        let value = try construct(fields, from: source, prefix: prefix, depth: depth, payload: payload, sourceCase: sourceCase)
        guard let payload else { return value }
        return Expression(source: ".\(payload.caseName)(\(value.source))", checks: value.checks)
    }

    private func construct(
        _ target: ResolvedSelectionSet,
        from source: ResolvedSelectionSet,
        prefix: String,
        depth: Int,
        payload: ResponseCase?,
        sourceCase: ResponseCase?
    ) throws -> Expression {
        let space = String(repeating: indent, count: depth)
        var arguments: [String] = []
        var checks: [String] = []
        for (key, selection) in target {
            switch selection {
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                guard condition != .always else { continue }
                let path = fragmentScope.map { $0 + "." + name } ?? key
                let membership = switch source[path]?.condition {
                case .always: "true"
                case nil: "false"
                default: prefix + membershipKey(fragmentScope == nil ? name : path)
                }
                arguments.append("\(membershipKey(name)): \(membership)")
            case .field(let field, let condition):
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
                    // Same-module memberwise construction can bypass decoding. Bind direct fields
                    // and check nested values in the same branch before reading immutable storage.
                    if prefix == "self." {
                        output = "__required_" + key
                        checks.append("let \(output) = \(input)")
                    } else {
                        checks.append(input + " != nil")
                        output = input + "!"
                    }
                } else {
                    output = input
                }
                let type = availability == .always || condition == .always ? field.type : field.asOptional().type
                let value = try project(type, from: stored.type, value: output, depth: depth + 1)
                var nestedChecks = value.checks
                var argument = value.source
                if let fragmentScope, condition != .always {
                    // A sibling may supply the value even when this fragment skipped it.
                    let path = fieldMembershipPath(fragment: fragmentScope, key: key)
                    switch source[path]?.condition {
                    case .always: break
                    case .never, nil:
                        argument = "nil"
                        nestedChecks = []
                    default:
                        let selected = prefix + membershipKey(path)
                        argument = "\(selected) ? \(argument) : nil"
                        if !nestedChecks.isEmpty { nestedChecks = ["(!\(selected) || (\(value.condition)))"] }
                    }
                }
                checks += nestedChecks
                arguments.append("\(label): \(argument)")
            }
        }
        if preserveMarkers {
            let plan = SelectionSetTypePlan(
                selectionSet: target,
                conformances: configuration.output.documents.fragments.conformances,
                markerKeys: payload?.markerKeys ?? []
            )
            for marker in plan.markerKeys {
                let value = sourceCase?.markerKeys.contains(marker) == false ? "nil" : prefix + marker
                arguments.append("\(marker): \(value)")
            }
        }
        let compact = ".init(" + arguments.joined(separator: ", ") + ")"
        if compact.count <= Self.lineLimit, !compact.contains("\n") {
            return Expression(source: compact, checks: checks)
        }
        return Expression(
            source: ".init(\n" + arguments.map { space + indent + $0 }.joined(separator: ",\n") + "\n" + space + ")",
            checks: checks
        )
    }

    private func project(
        _ target: ResolvedFieldType,
        from source: ResolvedFieldType,
        value: String,
        depth: Int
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
            let start = ["{ [selection = \(value)] in", space + indent + "switch selection {"]
            let end = [space + indent + "}", space + "}()"]
            var lines = start
            var validation = start
            var needsCheck = false
            for payload in cases {
                let expression = try projectPayload(
                    fields,
                    from: payload.selection,
                    sourceCase: payload,
                    prefix: "item\(depth).",
                    depth: depth + 2
                )
                let branch = space + indent + "case .\(payload.caseName)(let item\(depth)):"
                let statement = space + indent + indent + "return "
                lines += [branch, statement + expression.source]
                needsCheck = needsCheck || !expression.checks.isEmpty
                validation += [
                    expression.checks.isEmpty ? space + indent + "case .\(payload.caseName):" : branch,
                    statement + (expression.checks.isEmpty ? "true" : expression.condition),
                ]
            }
            return Expression(
                source: (lines + end).joined(separator: "\n"),
                checks: needsCheck ? ["(" + (validation + end).joined(separator: "\n") + ")"] : []
            )
        case .list(let inner), .optional(let inner):
            let variable = "item\(depth)"
            let space = String(repeating: indent, count: depth)
            let mapped = try project(inner, from: source, value: variable, depth: depth + 1)
            let source = "\(value).map { \(variable) in\n\(space)\(indent)\(mapped.source)\n\(space)}"
            guard !mapped.checks.isEmpty else { return Expression(source: source) }
            let predicate = "{ \(variable) in \(mapped.condition) }"
            if case .list = target {
                return Expression(source: source, checks: ["\(value).allSatisfy(\(predicate))"])
            }
            return Expression(source: source, checks: ["\(value).map(\(predicate)) != false"])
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
