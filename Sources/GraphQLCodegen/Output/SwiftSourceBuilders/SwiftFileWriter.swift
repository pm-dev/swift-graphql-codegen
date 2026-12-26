struct SwiftFileWriter {
    private let header: String?
    private let imports: [String]
    private var types: [SwiftTypeBuildable] = []

    init(header: String?, importedModules: [String]) {
        self.header = header
        self.imports = Set(importedModules.map { "import " + $0 }).sorted()
    }

    func source(configuration: Configuration) -> String {
        var lines: [String] = []
        if let header {
            lines.append(header)
        }
        lines.append(contentsOf: imports)
        lines.append("")
        for type in types {
            lines.append(contentsOf: type.build(configuration: configuration))
            lines.append("")
        }
        for type in types {
            lines += type.extensions(prefix: "", configuration: configuration)
        }
        if let lastLine = lines.last, lastLine.isEmpty {
            lines.removeLast()
        }
        return lines.joined(separator: "\n") + "\n"
    }

    mutating func addType(_ type: SwiftTypeBuildable) {
        types.append(type)
    }
}
