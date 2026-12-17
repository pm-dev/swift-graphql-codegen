struct Documents {
    let documents: [Document]
    let responseAliases: Set<String>
    let referencedFragments: [String: Document.Fragment]

    func fragment(_ name: String) throws -> Document.Fragment {
        guard let fragment = referencedFragments[name] else {
            throw Codegen.Error(description: "Unable to find fragment definition for \(name)")
        }
        return fragment
    }
}
