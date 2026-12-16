struct SwiftScalarNames: Sendable {
    let bool: String
    let double: String

    init(usedTypes: Set<String> = []) {
        self.bool = usedTypes.contains("Bool") ? "Swift.Bool" : "Bool"
        self.double = usedTypes.contains("Double") ? "Swift.Double" : "Double"
    }

    func nativeType(for name: String) -> String? {
        switch name {
        case "Boolean": bool
        case "Float": double
        case "String", "Int", "ID": name
        default: nil
        }
    }
}
