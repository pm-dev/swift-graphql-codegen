import Foundation

struct DirectoryScanError: Error, CustomStringConvertible {
    let description: String
}

extension FileManager {
    func regularFiles(in directory: URL, withSuffix suffix: String) throws -> [URL] {
        guard try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw DirectoryScanError(description: "Expected a directory, found a file: \(directory.path)")
        }
        var failure: Error?
        guard let entries = enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: .skipsHiddenFiles,
            errorHandler: { _, error in
                failure = error
                return false
            },
        ) else {
            throw DirectoryScanError(description: "Failed to enumerate directory: \(directory.path)")
        }

        var files: [URL] = []
        for case let url as URL in entries where url.lastPathComponent.hasSuffix(suffix) {
            if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                files.append(url)
            }
        }
        if let failure { throw failure }
        return files
    }
}
