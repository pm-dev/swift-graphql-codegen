/// A schema alias can qualify its own target. When a field cannot use that
/// alias, only the qualification supplied in the mapping is available.
struct ScalarPlan: Sendable {
    let aliasTarget: String?
    let directReference: String?
    let importedModule: String?
    let unqualifiedRoot: SwiftTypeIdentifier?

    init?(name: String, output: Configuration.Output, documentNames: Set<String>) {
        guard let mapping = output.schema.scalars.scalarMapping[name] else { return nil }
        let type = mapping.typeName
        let root = String(type.prefix { $0 != "." && $0 != ":" })
        if let module = mapping.module {
            self.importedModule = module.name
        } else if root == type {
            self.importedModule = type == name && StandardLibraryType(rawValue: type)?.module == "Foundation" ? "Foundation" : nil
        } else {
            // A document import alone cannot turn a generated path like Profile.Details into a module reference.
            let useDocumentImport = !documentNames.contains(root) || type.hasPrefix("\(root)::")
            let imported = output.schema.importedModules.contains(root)
                || (useDocumentImport && output.documents.importedModules.contains(root))
            self.importedModule = imported ? root : nil
        }

        let reference: String
        if let module = mapping.module, module.prefix {
            reference = "\(module.name)::\(type)"
        } else if type == "Swift.\(name)" {
            reference = "Swift::\(name)"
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
