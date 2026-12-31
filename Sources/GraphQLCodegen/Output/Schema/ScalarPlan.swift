/// A schema alias can qualify its own target. When a field cannot use that
/// alias, only the qualification supplied in the mapping is available.
struct ScalarPlan: Sendable {
    var aliasTarget: String?
    let directReference: String?
    let importedModule: String?
    let unqualifiedRoot: SwiftTypeIdentifier?

    init(name: String, mapping: Configuration.Output.Schema.Scalars.Scalar, imports: Set<String>) {
        let type = mapping.typeName
        let root = String(type.prefix { $0 != "." && $0 != ":" })
        if let module = mapping.module {
            self.importedModule = module.name
        } else if type == name, StandardLibraryType(rawValue: type)?.module == "Foundation" {
            self.importedModule = "Foundation"
        } else {
            // A dotted name can also refer to a generated type such as Profile.Details.
            self.importedModule = root != type && imports.contains(root) ? root : nil
        }

        let reference: String
        if let module = mapping.module, module.prefix {
            reference = "\(module.name)::\(type)"
        } else if type.hasPrefix("Swift.") {
            reference = "Swift::\(type.dropFirst("Swift.".count))"
        } else {
            reference = type
        }

        // Differently named mappings always need their schema alias.
        let sameName = type == name || type.hasSuffix(".\(name)") || type.hasSuffix("::\(name)")
        self.directReference = sameName ? reference : nil
        self.unqualifiedRoot = reference.contains("::") ? nil : SwiftTypeIdentifier(swiftName: root)
        if type[...].withoutSwiftModulePrefix == name, importedModule == nil || importedModule == "Swift" {
            self.aliasTarget = nil
        } else if type == name, let importedModule {
            self.aliasTarget = "\(importedModule)::\(name)"
        } else {
            self.aliasTarget = reference
        }
    }
}
