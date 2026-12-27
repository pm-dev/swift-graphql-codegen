/// Project merged fields into a named fragment or the common view of a response enum.
struct SelectionProjectionBuilder {
    private static let lineLimit = 100

    let configuration: Configuration
    let preserveMarkers: Bool
    let external: Bool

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
        flag: String?,
        source: ResolvedSelectionSet,
        sourceCase: ResponseCase?,
    ) throws -> [String] {
        let optional = flag != nil
        let access = configuration.output.documents.accessLevel == .public ? "public " : ""
        var lines = ["\(access)\(fragment.method(optional: optional)) {"]
        if let flag {
            lines.append(indent + "guard \(flag) else { return nil }")
        }
        var scoped = self
        scoped.fragmentScope = fragment.name
        scoped.guardedBySelection = optional
        let value = try scoped.projectPayload(
            fragment.selection,
            from: source,
            sourceCase: sourceCase,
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

    func commonField(_ key: String, target: ResolvedField, source: ResolvedField, optional: Bool) throws -> String {
        let projected = optional ? target.asOptional().type : target.type
        return try project(projected, from: source.type, value: "value." + identifier(key), depth: 2)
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
        from source: ResolvedSelectionSet,
        sourceCase: ResponseCase?,
        prefix: String,
        depth: Int,
        discriminator: SelectionCondition? = nil,
    ) throws -> String {
        func project(_ payload: ResponseCase?) throws -> String {
            let fields = payload?.selection ?? target
            let value = try construct(
                fields,
                from: source,
                prefix: prefix,
                depth: depth,
                payload: payload,
                sourceCase: sourceCase,
            )
            guard let payload else { return value }
            return ".\(payload.caseName)(\(value))"
        }

        let cases = target.responseCases
        guard let typename = sourceCase?.typename, let concrete = cases.first(where: { $0.typename == typename }) else {
            return try project(cases.last)
        }
        // A concrete case proves the discriminator was selected unless another path supplied it.
        let condition = target["__typename"]?.condition ?? .always
        if condition == .always || (fragmentScope == nil && condition == discriminator) {
            return try project(concrete)
        }
        switch projectedCondition(condition, for: "__typename", in: source) {
        case .always: return try project(concrete)
        case .never: return try project(cases.last)
        case let selected:
            let flag = SelectionProperties(source).flagName(for: selected, external: external)
            let branch = "\n" + String(repeating: indent, count: depth + 1)
            return try "\(prefix)\(flag)\(branch)? \(project(concrete))\(branch): \(project(cases.last))"
        }
    }

    private func construct(
        _ target: ResolvedSelectionSet,
        from source: ResolvedSelectionSet,
        prefix: String,
        depth: Int,
        payload: ResponseCase?,
        sourceCase: ResponseCase?,
    ) throws -> String {
        let space = String(repeating: indent, count: depth)
        lazy var properties = SelectionProperties(source)
        let targetProperties = SelectionProperties(target)
        var arguments: [String] = []
        for (key, selection) in target {
            guard case .field(let field, let condition) = selection else { continue }
            if key == "__typename", payload?.typename != nil { continue }
            // Swift accepts keywords as argument labels except for these two spellings.
            let label = key == "_" || key == "inout" ? identifier(key) : key
            guard condition != .never, case .field(let stored, let availability) = source[key] else {
                if condition != .always {
                    arguments.append("\(label): nil")
                    continue
                }
                throw Codegen.Error(description: "Missing response field '\(key)' in fragment projection")
            }
            var input = prefix + identifier(key)
            if availability != .always, condition == .always, !field.type.isOptional {
                // The selected branch decoded this non-null field with decode(_:forKey:).
                // Only generated code can build the immutable model with its selection flag.
                guard guardedBySelection, availability != .never else {
                    throw Codegen.Error(description: "Cannot guarantee required field '\(key)' in projection")
                }
                input += "!"
            }
            var nested = self
            var flag: String?
            if condition != .always {
                let selected = projectedCondition(condition, for: key, in: source)
                guard selected != .never else {
                    arguments.append("\(label): nil")
                    continue
                }
                if selected != .always {
                    nested.guardedBySelection = true
                    if selected != availability {
                        flag = prefix + properties.flagName(for: selected, external: external)
                    }
                }
            }
            let type = availability == .always || condition == .always ? field.type : field.asOptional().type
            let value = try nested.project(type, from: stored.type, value: input, depth: depth + 1)
            let argument = flag.map { "\($0) ? \(value) : nil" } ?? value
            arguments.append("\(label): \(argument)")
        }
        for (condition, flag) in targetProperties.flags {
            let value = switch projectedCondition(condition, for: flag.key, in: source) {
            case .always: "true"
            case .never: "false"
            case let selected: prefix + properties.flagName(for: selected, external: external)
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
            return compact
        }
        return ".init(\n" + arguments.map { space + indent + $0 }.joined(separator: ",\n") + "\n" + space + ")"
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
                return try projectPayload(fields, from: stored, sourceCase: nil, prefix: value + ".", depth: depth)
            }
            let space = String(repeating: indent, count: depth)
            let item = "item\(depth)"
            var lines = ["{ [selection = \(value)] in", space + indent + "switch selection {"]
            for payload in cases {
                let expression = try projectPayload(
                    fields,
                    from: payload.selection,
                    sourceCase: payload,
                    prefix: item + ".",
                    depth: depth + 2,
                    discriminator: stored["__typename"]?.condition,
                )
                let binding = payloadBinding(item, in: expression)
                lines.append(space + indent + "case .\(payload.caseName)\(binding):")
                lines.append(space + indent + indent + "return " + expression)
            }
            return (lines + [space + indent + "}", space + "}()"]).joined(separator: "\n")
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
