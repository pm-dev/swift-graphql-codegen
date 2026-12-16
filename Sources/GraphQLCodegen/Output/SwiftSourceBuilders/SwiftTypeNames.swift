struct SwiftTypeNames: Sendable {
    var shadowed: Set<String> = []

    subscript(type: StandardLibraryType) -> String {
        let name = type.rawValue
        return shadowed.contains(name) ? "\(type.module).\(name)" : name
    }

    func qualifiedName(_ name: String) -> String {
        guard let type = StandardLibraryType(rawValue: name) else { return name }
        return self[type]
    }

    func conformance(_ name: String) -> String {
        name == "@unchecked Sendable" ? "@unchecked \(self[.sendable])" : qualifiedName(name)
    }

    func nativeType(for name: String) -> String? {
        switch name {
        case "Boolean": self[.bool]
        case "Float": self[.double]
        case "String", "Int", "ID": name
        default: nil
        }
    }
}
