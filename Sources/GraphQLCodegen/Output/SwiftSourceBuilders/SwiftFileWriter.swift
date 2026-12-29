import Foundation

struct SwiftFileWriter {
    typealias Source = (body: String, externalExtensions: [(URL, String)])

    private let header: String?
    private let imports: [String]
    private var types: [SwiftTypeBuildable] = []

    init(header: String?, importedModules: [String]) {
        self.header = header
        self.imports = Set(importedModules.map { "import " + $0 }).sorted()
    }

    func source(configuration: Configuration) -> Source {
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
        let indent = configuration.output.indentation.string
        var externalExtensions: [(URL, String)] = []
        for type in types {
            type.forEachExtension(prefix: "") { path, destination, members in
                var block = ["extension \(path) {"]
                block += members.map { $0.isEmpty ? "" : indent + $0 }
                block += ["}", ""]
                if let destination {
                    externalExtensions.append((destination, block.joined(separator: "\n")))
                } else {
                    lines += block
                }
            }
        }
        if let lastLine = lines.last, lastLine.isEmpty {
            lines.removeLast()
        }
        return (lines.joined(separator: "\n") + "\n", externalExtensions)
    }

    mutating func addType(_ type: SwiftTypeBuildable) {
        types.append(type)
    }
}
