import Foundation
@preconcurrency import JavaScriptCore

struct GraphQLJS {
    enum Error: Swift.Error, CustomStringConvertible {
        case bundleEvaluationFailed(String)
        case bundleReadFailed(URL, String)
        case bundleResourceMissing
        case contextCreationFailed
        case inputRejected(function: String, message: String)
        case invocationFailed(function: String, message: String)
        case missingExport(String)
        case unexpectedResult(function: String, expected: String)

        var description: String {
            switch self {
            case .bundleEvaluationFailed(let message):
                "Failed to evaluate the bundled GraphQL JavaScript: \(message)"
            case .bundleReadFailed(let url, let message):
                "Failed to read the bundled GraphQL JavaScript at \(url.path): \(message)"
            case .bundleResourceMissing:
                "The bundled GraphQL JavaScript resource is missing."
            case .contextCreationFailed:
                "Failed to create a JavaScript context for GraphQL."
            case .inputRejected(let function, let message):
                "GraphQL input was rejected by \(function): \(message)"
            case .invocationFailed(let function, let message):
                "The GraphQL JavaScript function \(function) failed: \(message)"
            case .missingExport(let name):
                "The bundled GraphQL JavaScript does not export \(name)."
            case .unexpectedResult(let function, let expected):
                "The GraphQL JavaScript function \(function) did not return \(expected)."
            }
        }
    }

    private static let bundleContents: Result<String, Error> = {
        guard let url = Bundle.module.url(forResource: "graphql.bundle", withExtension: "js") else {
            return .failure(.bundleResourceMissing)
        }
        do {
            return try .success(String(contentsOf: url, encoding: .utf8))
        } catch {
            return .failure(.bundleReadFailed(url, String(describing: error)))
        }
    }()

    private let context: JSContext
    private let library: JSValue

    init() throws {
        let bundleContents = try Self.bundleContents.get()
        guard let context = JSContext() else {
            throw Error.contextCreationFailed
        }
        context.evaluateScript(bundleContents)
        if let exception = context.exception {
            throw Error.bundleEvaluationFailed(exception.toString() ?? "Unknown JavaScript exception")
        }
        guard let library = context.objectForKeyedSubscript("GraphQL"),
              library.isObject,
              !library.isNull,
              !library.isUndefined
        else {
            throw Error.missingExport("GraphQL")
        }
        self.context = context
        self.library = library
    }

    func canonicalize(_ sourceText: String) throws -> String {
        try stringResult(function: "canonicalizeDocument", arguments: [sourceText])
    }

    func introspectionQuery() throws -> String {
        try stringResult(function: "introspectionQuery", arguments: [])
    }

    func convertSDLSchema(_ sourceText: String) throws -> (data: Data, text: String) {
        let text = try stringResult(function: "convertSDLSchema", arguments: [sourceText])
        return (Data(text.utf8), text)
    }

    func findDeprecatedUsages(
        _ sourceTexts: [String],
        schemaJSON: String,
        excludeDeprecated: Bool,
    ) throws -> Data {
        let issues = try stringResult(
            function: "findDeprecatedUsages",
            arguments: [sourceTexts, schemaJSON, excludeDeprecated],
        )
        return Data(issues.utf8)
    }

    func parse(_ sourceText: String) throws -> GraphQLAST.Document {
        let result = try stringResult(function: "parseGraphQL", arguments: [sourceText])
        return try JSONDecoder().decode(GraphQLAST.Document.self, from: Data(result.utf8))
    }

    func validateDocuments(
        _ groups: [[Document.DefinitionLocation]],
        documents: [Document],
        insertions: [URL: [FragmentMarkers.Insertion]],
        schemaJSON: String,
    ) throws -> [[GraphQLIssue]] {
        let references = groups.map { group in
            group.map { ["file": $0.file.path, "start": $0.start] as [String: Any] }
        }
        let sources = documents.map { document in
            var source: [String: Any] = ["file": document.url.path, "text": document.sourceText]
            if let edits = insertions[document.url], !edits.isEmpty {
                source["rewritten"] = FragmentMarkers.applying(edits, to: document.sourceText[...], startingAt: 0)
                source["insertions"] = edits.map { ["offset": $0.offset, "length": $0.text.utf16.count] }
            }
            return source
        }
        let result = try stringResult(function: "validateDocuments", arguments: [references, schemaJSON, sources])
        return try JSONDecoder().decode([[GraphQLIssue]].self, from: Data(result.utf8))
    }

    private func stringResult(function name: String, arguments: [Any]) throws -> String {
        guard let function = library.objectForKeyedSubscript(name),
              function.isObject,
              !function.isNull,
              !function.isUndefined
        else {
            throw Error.missingExport(name)
        }
        context.exception = nil
        let result = function.call(withArguments: arguments)
        if let exception = context.exception {
            throw Error.invocationFailed(
                function: name,
                message: exception.toString() ?? "Unknown JavaScript exception",
            )
        }
        guard let result, result.isObject else {
            throw Error.unexpectedResult(function: name, expected: "an outcome object")
        }
        guard let statusValue = result.objectForKeyedSubscript("status"),
              statusValue.isString,
              let status = statusValue.toString()
        else {
            throw Error.unexpectedResult(function: name, expected: "an outcome status")
        }
        switch status {
        case "success":
            guard let value = result.objectForKeyedSubscript("value"),
                  value.isString,
                  let string = value.toString()
            else {
                throw Error.unexpectedResult(function: name, expected: "a string value")
            }
            return string
        case "invalidInput":
            guard let messageValue = result.objectForKeyedSubscript("message"),
                  messageValue.isString,
                  let message = messageValue.toString()
            else {
                throw Error.unexpectedResult(function: name, expected: "an input error message")
            }
            throw Error.inputRejected(function: name, message: message)
        default:
            throw Error.unexpectedResult(function: name, expected: "a recognized outcome status")
        }
    }
}
