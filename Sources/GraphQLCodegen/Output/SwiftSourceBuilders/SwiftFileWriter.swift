import Foundation

struct SwiftFileWriter {
    private var header: String?
    private var imports: [String] = []
    private var types: [SwiftTypeBuildable] = []

    func write(to file: URL, configuration: Configuration, using fileOutput: FileOutput) throws {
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
        for section in ExtensionSection.allCases {
            let extensions = types.flatMap { $0.extensions(in: section, prefix: "", configuration: configuration) }
            if !extensions.isEmpty {
                lines += ["// MARK: - \(section.rawValue)", ""] + extensions
            }
        }
        if let lastLine = lines.last, lastLine.isEmpty {
            lines.removeLast()
        }
        try fileOutput.write(lines, to: file)
    }

    mutating func setHeader(_ header: String?) {
        self.header = header
    }

    mutating func setImports(_ importedModules: any Sequence<String>) {
        imports = Set(importedModules.map { "import " + $0 }).sorted()
    }

    mutating func addType(_ type: SwiftTypeBuildable) {
        types.append(type)
    }
}
