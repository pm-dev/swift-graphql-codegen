struct RequestPayloadWriter: SupportOutput {
    /// The same fields drive the Encodable model and the URL query items.
    struct Field {
        enum ValueType {
            case string
            case anyEncodable
            case anyEncodableDictionary
        }

        let name: String
        let type: ValueType
        let optional: Bool

        var bodyItem: String {
            let value = type == .anyEncodable ? name : "AnyEncodable(\(name))"
            return "fields[\"\(name)\"] = \(value)"
        }

        func declaration(types: SwiftTypeNames) -> String {
            let swiftType = switch type {
            case .string: types[.string]
            case .anyEncodable: "AnyEncodable"
            case .anyEncodableDictionary: "[\(types[.string]): AnyEncodable]"
            }
            return "let \(name): \(swiftType)" + (optional ? "?" : "")
        }

        func queryItem(types: SwiftTypeNames) -> String {
            let value = optional ? name : "payload.\(name)"
            let encoded = type == .string
                ? value
                : "\(types[.string])(decoding: try jsonEncoder.encode(\(value)), as: \(types[.utf8]).self)"
            let append = "items.append(URLEncodedQueryItem(name: \"\(name)\", value: \(encoded)))"
            guard optional else { return append }
            return """
            if let \(name) = payload.\(name) {
                \(append)
            }
            """
        }
    }

    let plan: HTTPGenerationPlan
    let configuration: Configuration
    let topLevelTypeNames = [SwiftTypeIdentifier(swiftName: "GraphQLRequestPayload")]

    var fields: [Field] {
        var fields = [Field(name: "operationName", type: .string, optional: true)]
        if !plan.registeredOnly {
            fields.append(Field(name: "query", type: .string, optional: plan.persistence != .document))
        }
        fields.append(Field(name: "variables", type: .anyEncodable, optional: true))
        fields.append(Field(name: "extensions", type: .anyEncodableDictionary, optional: !plan.registeredOnly))
        return fields
    }

    var source: String {
        let declarations = fields
            .map { accessLevel + $0.declaration(types: types) }
            .joined(separator: "\n")
        let bodyItems = fields.map(\.bodyItem).joined(separator: "\n")
        return """
        /// The GraphQL fields to send, with persistence already applied.
        \(accessLevel)struct GraphQLRequestPayload: \(types[.encodable]) {
        \(declarations.indented())

        \(initializer.indented())

            \(accessLevel)func encode(to encoder: \(types[.encoder])) throws {
                // String dictionary keys preserve GraphQL parameter names under JSON key conversion.
                var fields: [\(types[.string]): AnyEncodable] = [:]
        \(bodyItems.indented(by: 2))
                var container = encoder.singleValueContainer()
                try container.encode(fields)
            }
        }
        """
    }

    private var initializer: String {
        var parameters = "_ operation: Operation"
        let common = """
        self.operationName = Operation.operationName
        self.variables = operation.requestVariables
        """
        var assignments = [common]
        let fullDocument = """
        self.query = Operation.document
        self.extensions = operation.extensions
        """
        var prefix = ""
        switch plan.persistence {
        case .document:
            assignments.append(fullDocument)
        case .registeredOnly:
            assignments.append(persistedExtensions)
        case .registeredOrDocument:
            parameters += ", useRegisteredOperation: \(types[.bool])"
            assignments.append("""
            if useRegisteredOperation {
                self.query = nil
            \(persistedExtensions.indented())
            } else {
            \(fullDocument.indented())
            }
            """)
        case .automatic:
            prefix = "enum Mode { case document, hashOnly, hashAndDocument }\n\n"
            parameters += ", mode: Mode"
            assignments.append("""
            if mode == .document {
            \(fullDocument.indented())
            } else {
                self.query = mode == .hashOnly ? nil : Operation.document
            \(persistedExtensions.indented())
            }
            """)
        }
        let constraint = plan.identifierScope?.name ?? "GraphQLOperation"
        var source = """
        \(prefix)init<Operation: \(constraint)>(\(parameters)) {
        \(assignments.joined(separator: "\n").indented())
        }
        """
        if plan.retry != nil && plan.includesSubscriptions {
            source += """


            init<Operation: GraphQLSubscription>(_ operation: Operation) {
            \(common.indented())
            \(fullDocument.indented())
            }
            """
        }
        return source
    }

    private var persistedExtensions: String {
        """
        var extensions = operation.extensions ?? [:]
        extensions["persistedQuery"] = AnyEncodable([
            "version": AnyEncodable(1),
            "sha256Hash": AnyEncodable(Operation.operationIdentifier)
        ])
        self.extensions = extensions
        """
    }
}
