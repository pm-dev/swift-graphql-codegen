import Foundation

/// Marker insertions change UTF-16 offsets and columns, but never line numbers.
struct ValidationSource {
    let text: String

    private let insertions: [FragmentMarkers.Insertion]

    init(document: Document, insertions: [FragmentMarkers.Insertion]) {
        self.insertions = insertions
        self.text = FragmentMarkers.applying(insertions, to: document.sourceText[...], startingAt: 0)
    }

    func rewrittenOffset(_ offset: Int) -> Int {
        insertions.reduce(offset) { result, insertion in
            insertion.offset < offset ? result + insertion.text.utf16.count : result
        }
    }

    fileprivate func originalLocation(_ location: GraphQLIssue.Location) -> GraphQLIssue.Location {
        guard !insertions.isEmpty else { return location }
        var lineStart = text.startIndex
        for _ in 1 ..< location.line {
            guard let newline = text[lineStart...].firstIndex(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) else {
                return location
            }
            lineStart = text.index(after: newline)
        }
        let start = lineStart.utf16Offset(in: text)
        let offsetInFile = start + location.column - 1
        var column = location.column
        var shift = 0
        for (offset, marker) in insertions.sorted(by: { $0.offset < $1.offset }) {
            let position = offset + shift
            if position >= offsetInFile { break }
            let length = marker.utf16.count
            if position >= start { column -= min(length, offsetInFile - position) }
            shift += length
        }
        return GraphQLIssue.Location(file: location.file, line: location.line, column: column)
    }
}

extension GraphQLIssue {
    func originalIssue(in sources: [String: ValidationSource]) -> Self {
        let originalLocations = locations?.map { location in
            guard let file = location.file, let source = sources[file] else { return location }
            return source.originalLocation(location)
        }
        return Self(message: message, locations: originalLocations)
    }
}
