import Synchronization

struct DocumentContext {
    private final class ResponseModel: Sendable {
        let model = Mutex<SwiftTypeBuilder?>(nil)
    }

    let fragments: [String: ResolvedSelectionSet]

    private let shared: [ResolvedOperation.Response.ID: ResponseModel]

    init(_ documents: ResolvedDocuments) {
        var fragments: [String: ResolvedSelectionSet] = [:]
        var seen = Set<ResolvedOperation.Response.ID>()
        var shared: [ResolvedOperation.Response.ID: ResponseModel] = [:]
        for document in documents.documents {
            for definition in document.resolvedDefinitions {
                switch definition {
                case .fragment(let fragment):
                    fragments[fragment.fragment.ast.name.value] = fragment.resolvedSelectionSet
                case .operation(let operation):
                    let id = operation.response.id
                    if !seen.insert(id).inserted, shared[id] == nil {
                        shared[id] = ResponseModel()
                    }
                }
            }
        }
        self.fragments = fragments
        self.shared = shared
    }

    func responseModel(
        for response: ResolvedOperation.Response,
        build: () throws -> SwiftTypeBuilder
    ) throws -> SwiftTypeBuilder {
        guard let cached = shared[response.id] else { return try build() }
        return try cached.model.withLock { model in
            if let model { return model }
            let built = try build()
            model = built
            return built
        }
    }
}
