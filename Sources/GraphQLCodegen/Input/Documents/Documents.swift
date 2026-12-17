struct Documents {
    let documents: [Document]
    let fragmentLookup: [String: Document.Fragment]

    func fragment(_ name: String) throws -> Document.Fragment {
        guard let fragment = fragmentLookup[name] else {
            throw Codegen.Error(description: "Unable to find fragment definition for \(name)")
        }
        return fragment
    }
}
