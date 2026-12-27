import Foundation
import OrderedCollections

enum SelectionSetError: Error {
    case fragmentSpreadNeedsTypename(fragmentSpread: String)
    case selectionSetNeedsTypename(field: String, fragmentSpread: String)

    func diagnostic(in document: Document, definition: String) -> Codegen.Error {
        let location: String
        let fragment: String
        switch self {
        case .fragmentSpreadNeedsTypename(let spread):
            location = "on \(definition)"
            fragment = spread
        case .selectionSetNeedsTypename(let field, let spread):
            location = "in selection set under the '\(field)' field"
            fragment = spread
        }
        return Codegen.Error(description: """
        \(document.url)
        '__typename' needed \(location).
        Select an unconditional, unaliased '__typename' here to resolve '...\(fragment)'.
        """)
    }
}

struct ResponseModelBuilder {
    let context: DocumentContext
    let file: URL

    var configuration: Configuration
    let conformances: OrderedSet<String>

    var isPublic: Bool { configuration.output.documents.accessLevel == .public }

    init(context: DocumentContext, configuration: Configuration, file: URL) {
        self.file = file
        self.context = context
        self.configuration = configuration

        var protocols = OrderedSet(configuration.output.documents.modelConformances)
        if !protocols.includesDecodable {
            let coding = protocols.remove("Encodable") == nil ? "Decodable" : "Codable"
            protocols.insert(coding, at: 0)
        }
        self.conformances = protocols
    }

    func externalProjectionFile(for path: String) -> URL? {
        let fragment = path.hasPrefix("...") ? String(path.dropFirst(3)) : String(path.prefix { $0 != "." })
        guard let destination = context.projectionFiles[fragment], destination != file else { return nil }
        return destination
    }

    func build(name: String, description: String? = nil, selection: ResolvedSelectionSet) throws -> SwiftTypeBuilder {
        let cases = selection.responseCases
        if !cases.isEmpty {
            let plan = SelectionSetTypePlan(selectionSet: selection)
            let nestedNames = cases.map(\.typeName) + plan.declarations.map(\.name.unescaped)
            var scoped = self
            scoped.configuration.output.typeNames.nested.formUnion(nestedNames)
            let shadowsEnum = nestedNames.contains { identifier($0) == name }
            let needsAlias = shadowsEnum && plan.fields.contains { $0.type.unwrappedMap() != nil }
            return try scoped.buildEnum(name: name, description: description, selection: selection, needsAlias: needsAlias)
        }
        var model = makeStruct(name: name, description: description)
        try model.addSelectionSet(selection, using: self)
        return model.builder
    }

    func makeStruct(name: String, description: String? = nil) -> SwiftStructBuilder {
        SwiftStructBuilder(
            description: description,
            isPublic: isPublic,
            name: name,
            conformances: conformances.map(configuration.output.typeNames.conformance),
        )
    }

    func nestedType(_ responseKey: String, _ selection: ResolvedSelection) throws -> SwiftTypeBuilder? {
        guard case .field(let field, _) = selection, let map = field.type.unwrappedMap() else { return nil }
        do {
            return try build(name: SwiftTypeIdentifier(capitalizing: responseKey).source, selection: map)
        } catch SelectionSetError.fragmentSpreadNeedsTypename(let fragmentSpread) {
            throw SelectionSetError.selectionSetNeedsTypename(field: responseKey, fragmentSpread: fragmentSpread)
        }
    }
}
