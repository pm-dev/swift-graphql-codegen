import Foundation

struct SupportWriter {
    private let destinationPath: URL
    private let preamble: [String]
    private let outputs: [any SupportOutput]

    var topLevelDeclarations: [GeneratedTypeDeclaration] {
        outputs.flatMap(\.topLevelTypeNames).map { typeName in
            GeneratedTypeDeclaration(
                name: typeName,
                origin: .support(typeName.unescaped)
            )
        }
    }

    init(
        configuration: Configuration,
        hasMutation: Bool,
        hasSubscription: Bool,
        requiresIndirectNullable: Bool,
        requiresResponseDecodingContext: Bool
    ) {
        var outputs: [any SupportOutput] = [
            AnyEncodableWriter(configuration: configuration),
            GraphQLEnumWriter(configuration: configuration),
            GraphQLErrorWriter(configuration: configuration),
            GraphQLHasDefaultWriter(configuration: configuration),
            GraphQLNullableWriter(
                configuration: configuration,
                requiresIndirectNullable: requiresIndirectNullable
            ),
            GraphQLResponseWriter(
                configuration: configuration,
                requiresResponseDecodingContext: requiresResponseDecodingContext
            ),
            JSONValueWriter(configuration: configuration),
        ]
        var preamble: [String] = []
        if let header = configuration.output.support.header {
            preamble.append(header)
        }
        if let httpSupport = configuration.output.support.HTTPSupport {
            let plan = HTTPGenerationPlan(httpSupport: httpSupport, hasSubscription: hasSubscription)
            if plan.persistence != nil {
                preamble.append("import CryptoKit")
            }
            preamble.append("import Foundation")

            let payload = RequestPayloadWriter(plan: plan, configuration: configuration)
            let httpOutputs: [any SupportOutput] = [
                payload,
                GraphQLOperationWriter(
                    configuration: configuration,
                    hasMutation: hasMutation,
                    hasSubscription: hasSubscription,
                    requiresResponseDecodingContext: requiresResponseDecodingContext
                ),
                HTTPBodyEncoderWriter(configuration: configuration),
                URLSessionWriter(plan: plan, configuration: configuration),
            ]
            outputs.append(contentsOf: httpOutputs)
            if plan.enablesGETQueries {
                outputs.append(URLQueryEncoderWriter(configuration: configuration, fields: payload.fields))
            }
            if plan.includesSubscriptions {
                outputs.append(SubscriptionWriter(plan: plan, configuration: configuration))
            }
            outputs.append(GraphQLRequestWriter(
                plan: plan,
                configuration: configuration,
                requiresResponseDecodingContext: requiresResponseDecodingContext
            ))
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
            using: fileOutput
        )
    }
}
