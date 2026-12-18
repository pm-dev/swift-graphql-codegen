func membershipKey(_ fragment: String) -> String {
    guard fragment.contains(".") else { return "__has" + fragment.capitalizedFirst }
    return "__path" + fragment.split(separator: ".").map { "\($0.count)_\($0)" }.joined()
}

/// Construct the fragment's nominal types from the response's merged fields.
/// A conditional spread can require a field that is optional on the enclosing model.
struct FragmentProjectionBuilder {
    private struct Expression {
        let source: String
        var isThrowing = false

        var attempted: String { (isThrowing ? "try " : "") + source }
    }

    let configuration: Configuration

    let fragment: String

    private var indent: String { configuration.output.indentation.string }

    func build(
        condition: SelectionCondition,
        target: ResolvedSelectionSet,
        source: ResolvedSelectionSet
    ) throws -> [String] {
        let name = fragment
        let optional = condition != .always
        let access = configuration.output.documents.accessLevel == .public ? "public " : ""
        let type = configuration.output.typeNames.fragmentType(name)
        let key = SelectionSetTypePlan.fragmentPropertyName(for: name)
        var lines = ["\(access)var \(key): \(type)\(optional ? "?" : "") {"]
        if optional { lines.append(indent + "guard \(membershipKey(name)) else { return nil }") }
        let value = try construct(target, from: source, prefix: "self.", depth: 1)
        if value.isThrowing {
            guard optional else {
                throw Codegen.Error(description: "Cannot guarantee required fields for ...\(name)")
            }
            let error = configuration.output.typeNames[.decodingError]
            lines += [
                indent + "func required<T>(_ value: T?) throws -> T {",
                indent + indent +
                    "guard let value else { throw \(error).dataCorrupted(.init(codingPath: [], debugDescription: \"Missing field\")) }",
                indent + indent + "return value",
                indent + "}",
            ]
        }
        lines += (indent + "return " + (value.isThrowing ? "try? " : "") + value.source).components(separatedBy: "\n")
        lines.append("}")
        if target.hasDeprecatedFields { lines.insert(SwiftTypeBuilder.ignoreDeprecations, at: 0) }
        return lines
    }

    private func construct(
        _ target: ResolvedSelectionSet,
        from source: ResolvedSelectionSet,
        prefix: String,
        depth: Int
    ) throws -> Expression {
        let space = String(repeating: indent, count: depth)
        var arguments: [String] = []
        var isThrowing = false
        for (key, selection) in target {
            switch selection {
            case .fragmentSpread(let name, let condition), .membership(let name, let condition):
                guard condition != .always else { continue }
                let path = fragment + "." + name
                let membership = switch source[path]?.condition {
                case .always: "true"
                case nil: "false"
                default: prefix + membershipKey(path)
                }
                arguments.append("\(membershipKey(name)): \(membership)")
            case .field(let field, let condition):
                guard case .field(let stored, let availability) = source[key] else {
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
                arguments.append("\(property): \(value.source)")
            }
        }
        if configuration.output.documents.fragments.conformances.includesEncodable {
            let plan = SelectionSetTypePlan(
                selectionSet: target,
                conformances: configuration.output.documents.fragments.conformances
            )
            for marker in plan.markerKeys {
                arguments.append("\(marker): \(prefix)\(marker)")
            }
        }
        return Expression(
            source: ".init(\n" + arguments.map { space + indent + $0 }.joined(separator: ",\n") + "\n" + space + ")",
            isThrowing: isThrowing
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
            return try construct(fields, from: stored, prefix: value + ".", depth: depth)
        case .list(let inner), .optional(let inner):
            let variable = "item\(depth)"
            let space = String(repeating: indent, count: depth)
            let mapped = try project(inner, from: source, value: variable, depth: depth + 1)
            return Expression(
                source: "\(value).map { \(variable) in\n\(space)\(indent)\(mapped.attempted)\n\(space)}",
                isThrowing: mapped.isThrowing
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
    fileprivate var hasDeprecatedFields: Bool {
        values.contains { selection in
            guard case .field(let field, _) = selection else { return false }
            return field.hasDeprecatedFields
        }
    }
}

extension ResolvedField {
    fileprivate var hasDeprecatedFields: Bool {
        deprecation != nil || type.unwrappedMap()?.hasDeprecatedFields == true
    }
}
