struct RequestPayloadWriter: SupportOutput {
    /// The same fields drive the Encodable model and the URL query items.
    struct Field {
        let name: String
        let type: String
        let optional: Bool
        let json: Bool

        var declaration: String {
            "let \(name): \(type)" + (optional ? "?" : "")
        }

        func queryItem(types: SwiftTypeNames) -> String {
            let value = optional ? name : "payload.\(name)"
            let encoded = json
                ? "\(types[.string])(decoding: try jsonEncoder.encode(\(value)), as: \(types[.utf8]).self)"
                : value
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
        let string = types[.string]
        var fields = [Field(name: "operationName", type: string, optional: true, json: false)]
        if !plan.registeredOnly {
            fields.append(Field(name: "query", type: string, optional: plan.persistence != .document, json: false))
        }
        fields.append(Field(name: "variables", type: "AnyEncodable", optional: true, json: true))
        fields.append(Field(
            name: "extensions",
            type: "[\(string): AnyEncodable]",
            optional: !plan.registeredOnly,
            json: true,
        ))
        return fields
    }

    var source: String {
        let declarations = fields.map { accessLevel + $0.declaration }.joined(separator: "\n")
        return """
        /// The GraphQL fields to send, with persistence already applied.
        \(accessLevel)struct GraphQLRequestPayload: \(types[.encodable]) {
        \(declarations.indented())

        \(initializer.indented())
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
        let constraint = plan.identifierScope?.name ?? plan.operationProtocol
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
