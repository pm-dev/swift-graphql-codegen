import Foundation

struct CodegenFixture {
    let directory: URL
    let operationsDirectory: URL
    let schemaTypesDirectory: URL
    let schemaURL: URL

    init(schema: String, documents: [String: String]) throws {
        self.directory = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString,
            directoryHint: .isDirectory
        )
        self.operationsDirectory = directory.appending(path: "Operations", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: operationsDirectory, withIntermediateDirectories: true)
        self.schemaURL = directory.appending(path: "schema.sdl", directoryHint: .notDirectory)
        try schema.write(to: schemaURL, atomically: true, encoding: .utf8)
        for (fileName, sourceText) in documents {
            try sourceText.write(
                to: operationsDirectory.appending(path: fileName, directoryHint: .notDirectory),
                atomically: true,
                encoding: .utf8
            )
        }
        self.schemaTypesDirectory = directory.appending(path: "SchemaTypes", directoryHint: .isDirectory)
    }
}
