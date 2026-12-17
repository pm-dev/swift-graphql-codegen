import Foundation

struct GraphQLSource {
    let url: URL
    let text: String

    init(contentsOf url: URL) throws {
        self.url = url
        self.text = try String(contentsOf: url, encoding: .utf8)
    }

    func parse<T>(_ parse: (String) throws -> T) throws -> T {
        do {
            return try parse(text)
        } catch {
            throw Codegen.Error(description: "\(url.path): \(error)")
        }
    }
}
