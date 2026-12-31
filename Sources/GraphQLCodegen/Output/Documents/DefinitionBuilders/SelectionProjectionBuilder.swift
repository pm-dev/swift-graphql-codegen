/// Project merged fields into a named fragment or the common view of a response enum.
struct SelectionProjectionBuilder {
    private static let lineLimit = 100

    private let configuration: Configuration
    private let preserveMarkers: Bool
    private let external: Bool

    private var guardedBySelection = false
    private var fragmentScope: String?

    private var indent: String { configuration.output.indentation.string }

    init(configuration: Configuration, preserveMarkers: Bool, external: Bool = false) {
        self.configuration = configuration
        self.preserveMarkers = preserveMarkers
        self.external = external
    }

    func fragment(
        _ fragment: FragmentProjection,
        condition: SelectionCondition,
        source: SelectionProperties,
    ) throws -> [String] {
        let optional = condition != .always
        let access = configuration.output.documents.accessLevel == .public ? "public " : ""
        var lines = ["\(access)\(fragment.method(optional: optional)) {"]
        if optional {
            let flag = source.flagName(for: condition, external: external)
            lines.append(indent + "guard \(flag) else { return nil }")
        }
        var scoped = self
        scoped.fragmentScope = fragment.name
        scoped.guardedBySelection = optional
        let value = try scoped.projectPayload(
            fragment.selection,
            from: source,
            prefix: optional ? "self." : "",
            depth: 1,
        )
        if !optional, !value.contains("\n"), lines[0].count + value.count + 3 <= Self.lineLimit {
            lines[0] += " " + value + " }"
        } else {
            let statement = optional ? "return " : ""
            lines += (indent + statement + value).components(separatedBy: "\n")
            lines.append("}")
        }
        if fragment.selection.hasDeprecatedFields { lines.insert(SwiftTypeBuilder.ignoreDeprecations, at: 0) }
        return lines
    }

    func payloadBinding(_ name: String, in expression: String) -> String {
        expression.contains(name + ".") ? "(let \(name))" : ""
    }

    func commonField(_ key: String, target: ResolvedFieldType, source: ResolvedFieldType) throws -> String {
        try project(target, from: source, value: "value." + identifier(key), depth: 2)
    }

    /// Only named fragments need to translate the target condition into the
    /// source model's scope. Common projections retain their own conditions.
    private func projectedCondition(
        _ condition: SelectionCondition,
        for key: String,
        in source: ResolvedSelectionSet,
    ) -> SelectionCondition {
        guard let fragmentScope else { return condition }
        return source[fragmentScope + "." + key]?.condition ?? .never
    }

    private func projectPayload(
        _ target: ResolvedSelectionSet,
        from source: SelectionProperties,
        prefix: String,
        depth: Int,
        discriminator: SelectionCondition? = nil,
    ) throws -> String {
        func project(_ payload: ResponseCase?, at depth: Int) throws -> String {
            let properties = SelectionProperties(target, payload: payload, preserveMarkers: preserveMarkers)
            let value = try construct(properties, from: source, prefix: prefix, depth: depth)
            guard let payload else { return value }
            return ".\(payload.caseName)(\(value))"
        }

        let cases = target.responseCases
        guard let typename = source.typename, let concrete = cases.first(where: { $0.typename == typename }) else {
            return try project(cases.last, at: depth)
        }
        // A concrete case proves the discriminator was selected unless another path supplied it.
        let condition = target["__typename"]?.condition ?? .always
        if condition == .always || (fragmentScope == nil && condition == discriminator) {
            return try project(concrete, at: depth)
        }
        switch projectedCondition(condition, for: "__typename", in: source.selection) {
        case .always: return try project(concrete, at: depth)
        case .never: return try project(cases.last, at: depth)
        case let selected:
            let flag = source.flagName(for: selected, external: external)
            let branch = "\n" + String(repeating: indent, count: depth + 1)
            let selectedCase = try project(concrete, at: depth + 1)
            let fallback = try project(cases.last, at: depth + 1)
            return "\(prefix)\(flag)\(branch)? \(selectedCase)\(branch): \(fallback)"
        }
    }

    private func construct(
        _ target: SelectionProperties,
        from source: SelectionProperties,
        prefix: String,
        depth: Int,
    ) throws -> String {
        let space = String(repeating: indent, count: depth)
        var arguments: [String] = []
        for (key, selection) in target.selection {
            guard case .field(let field, let condition) = selection else { continue }
            if key == "__typename", target.typename != nil { continue }
            let storage = target.masks[key]?.storage ?? key
            let label = argumentLabel(storage)
            guard case .field(let stored, let availability) = source.selection[key] else {
                if condition != .always {
                    arguments.append("\(label): nil")
                    continue
                }
                throw Codegen.Error(description: "Missing response field '\(key)' in fragment projection")
            }
            let property = external ? source.masks[key]?.reader : source.masks[key]?.storage
            var input = memberReference(property ?? key, prefix: prefix)
            if availability != .always, condition == .always, !field.type.isOptional {
                // The selected branch decoded this non-null field with decode(_:forKey:).
                // Only generated code can build the immutable model with its selection flag.
                guard guardedBySelection else {
                    throw Codegen.Error(description: "Cannot guarantee required field '\(key)' in projection")
                }
                input += "!"
            }
            var nested = self
            var flag: String?
            if condition != .always {
                let selected = projectedCondition(condition, for: key, in: source.selection)
                guard selected != .never else {
                    arguments.append("\(label): nil")
                    continue
                }
                if selected != .always {
                    nested.guardedBySelection = true
                    if selected != availability {
                        flag = prefix + source.flagName(for: selected, external: external)
                    }
                }
            }
            let type = field.type.optional(if: availability != .always && condition != .always)
            let value = try nested.project(type, from: stored.type, value: input, depth: depth + 1)
            let argument = flag.map { "\($0) ? \(value) : nil" } ?? value
            arguments.append("\(label): \(argument)")
        }
        for (condition, flag) in target.flags {
            let value = switch projectedCondition(condition, for: flag.key, in: source.selection) {
            case .always: "true"
            case .never: "false"
            case let selected: prefix + source.flagName(for: selected, external: external)
            }
            arguments.append("\(flag.name): \(value)")
        }
        if preserveMarkers {
            for marker in target.markerKeys {
                let value = source.markerKeys.contains(marker) ? prefix + marker : "nil"
                arguments.append("\(marker): \(value)")
            }
        }
        let inlineArguments = arguments.joined(separator: ", ")
        let compact = ".init(\(inlineArguments))"
        if compact.count <= Self.lineLimit, !compact.contains("\n") {
            return compact
        }
        let argumentIndent = space + indent
        let multilineArguments = arguments
            .map { argumentIndent + $0 }
            .joined(separator: ",\n")
        return ".init(\n\(multilineArguments)\n\(space))"
    }

    private func project(
        _ target: ResolvedFieldType,
        from source: ResolvedFieldType,
        value: String,
        depth: Int,
    ) throws -> String {
        guard target.unwrappedMap() != nil else { return value }
        switch target {
        case .scalar: return value
        case .map(let fields):
            guard let stored = source.unwrappedMap() else { throw Codegen.Error(description: "Missing nested selection") }
            let cases = stored.responseCases
            if cases.isEmpty {
                let source = SelectionProperties(stored, preserveMarkers: preserveMarkers)
                return try projectPayload(fields, from: source, prefix: value + ".", depth: depth)
            }
            let space = String(repeating: indent, count: depth)
            let item = "item\(depth)"
            let switchIndent = space + indent
            var lines = ["{ [selection = \(value)] in", switchIndent + "switch selection {"]
            for payload in cases {
                let expression = try projectPayload(
                    fields,
                    from: SelectionProperties(stored, payload: payload, preserveMarkers: preserveMarkers),
                    prefix: item + ".",
                    depth: depth + 2,
                    discriminator: stored["__typename"]?.condition,
                )
                let binding = payloadBinding(item, in: expression)
                lines.append("\(switchIndent)case .\(payload.caseName)\(binding):")
                lines.append("\(switchIndent)\(indent)return \(expression)")
            }
            lines.append(switchIndent + "}")
            lines.append(space + "}()")
            return lines.joined(separator: "\n")
        case .list(let inner), .optional(let inner):
            let space = String(repeating: indent, count: depth)
            let mapped = try project(inner, from: source, value: "$0", depth: depth + 1)
            let parameters = mapped.contains("$0") ? "" : " _ in"
            let compact = "\(value).map {\(parameters) \(mapped) }"
            if compact.count <= Self.lineLimit, !compact.contains("\n") {
                return compact
            }
            return "\(value).map {\(parameters)\n\(space)\(indent)\(mapped)\n\(space)}"
        }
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
