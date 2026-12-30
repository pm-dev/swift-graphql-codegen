import Foundation

struct SupportWriter {
    private let destinationPath: URL
    private let preamble: [String]
    private let outputs: [any SupportOutput]

    var topLevelDeclarations: [GeneratedTypeDeclaration] {
        outputs.flatMap(\.topLevelTypeNames).map { typeName in
            GeneratedTypeDeclaration(
                name: typeName,
                origin: .support(typeName.unescaped),
            )
        }
    }

    init(
        configuration: Configuration,
        httpPlan: HTTPGenerationPlan?,
        requiresIndirectNullable: Bool,
        decodingRequirements: ResolvedDocuments.DecodingRequirements,
    ) {
        var outputs: [any SupportOutput] = [
            AnyEncodableWriter(configuration: configuration),
            GraphQLEnumWriter(configuration: configuration),
            GraphQLErrorWriter(configuration: configuration),
            GraphQLHasDefaultWriter(configuration: configuration),
            GraphQLNullableWriter(
                configuration: configuration,
                requiresIndirectNullable: requiresIndirectNullable,
            ),
            GraphQLResponseWriter(
                configuration: configuration,
                decodingRequirements: decodingRequirements,
            ),
            JSONValueWriter(configuration: configuration),
        ]
        var preamble: [String] = []
        if let header = configuration.output.support.header {
            preamble.append(header)
        }
        if let plan = httpPlan {
            if plan.hashesAtRuntime {
                preamble.append("import CryptoKit")
            }
            preamble.append("import Foundation")

            outputs.append(GraphQLOperationWriter(configuration: configuration, plan: plan))
            if !plan.kinds.isEmpty {
                let payload = RequestPayloadWriter(plan: plan, configuration: configuration)
                outputs.append(payload)
                outputs.append(HTTPBodyEncoderWriter(configuration: configuration))
                outputs.append(URLSessionWriter(plan: plan, configuration: configuration))
                if plan.usesGET {
                    outputs.append(URLQueryEncoderWriter(
                        configuration: configuration,
                        fields: payload.fields,
                        includeBodyEncoder: plan.retry == .method,
                    ))
                }
                if plan.includesSubscriptions {
                    outputs.append(SubscriptionWriter(plan: plan, configuration: configuration))
                }
                outputs.append(GraphQLRequestWriter(plan: plan, configuration: configuration))
            }
        }
        self.destinationPath = configuration.output.support.directory
        self.preamble = preamble
        self.outputs = outputs
    }

    func write(using fileOutput: FileOutput) throws {
        fileOutput.createDirectory(at: destinationPath)

        var sections: [String] = []
        if !preamble.isEmpty {
            sections.append(preamble.joined(separator: "\n"))
        }
        sections.append(contentsOf: outputs.map(\.indentedSource))
        let source = sections.joined(separator: "\n\n") + "\n"
        try source.write(
            to: destinationPath.appending(path: "Support.swift", directoryHint: .notDirectory),
            using: fileOutput,
        )
    }
}
