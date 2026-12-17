import Foundation

struct DocumentScanner {
    struct DocumentFile {
        let relativePath: String
        let url: URL
    }

    let directories: [URL]

    func scan(
        excluding excludedURL: URL?,
        requiringUniqueFilenames: Bool
    ) throws -> [DocumentFile] {
        let excludedURL = excludedURL?.standardizedFileURL
        var documentByURL: [URL: (document: DocumentFile, sourceRootDepth: Int)] = [:]
        for directory in directories.sorted(by: { $0.path < $1.path }) {
            let sourceRoot = directory.standardizedFileURL.pathComponents
            for url in try FileManager.default.regularFiles(in: directory, withSuffix: ".graphql") {
                let standardizedURL = url.standardizedFileURL
                if let excludedURL, standardizedURL == excludedURL {
                    continue
                }
                let document = DocumentFile(
                    relativePath: standardizedURL.pathComponents
                        .dropFirst(sourceRoot.count)
                        .joined(separator: "/"),
                    url: url
                )
                if documentByURL[standardizedURL]?.sourceRootDepth ?? -1 < sourceRoot.count {
                    documentByURL[standardizedURL] = (document, sourceRoot.count)
                }
            }
        }
        let documents = documentByURL
            .sorted { $0.key.path < $1.key.path }
            .map(\.value.document)
        guard requiringUniqueFilenames else {
            return documents
        }
        var documentByFilename: [String: URL] = [:]
        for document in documents {
            let filename = document.url.lastPathComponent
            let key = filename.folding(options: .caseInsensitive, locale: nil)
            if let existingDocument = documentByFilename.updateValue(document.url, forKey: key) {
                throw DirectoryScanError(description: """
                GraphQL document filenames must be unique ignoring case in a shared output directory.
                Rename one file or generate beside each definition.
                Sources:
                \(existingDocument.path)
                \(document.url.path)
                """)
            }
        }
        return documents
    }
}
