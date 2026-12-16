struct SwiftTypeNames: Sendable {
    var shadowed: Set<String> = []

    subscript(name: String) -> String {
        guard shadowed.contains(name) else { return name }
        switch name {
        case "CharacterSet", "Data", "HTTPURLResponse", "JSONDecoder", "JSONEncoder",
             "URL", "URLComponents", "URLRequest", "URLResponse", "URLSession":
            return "Foundation.\(name)"
        case "Array", "AsyncThrowingStream", "Bool", "CaseIterable", "Codable", "CodingKey",
             "CodingUserInfoKey", "Decodable", "Decoder", "DecodingError", "Double", "Encodable",
             "Encoder", "EncodingError", "Equatable", "Error", "Hashable", "KeyedEncodingContainer",
             "Never", "RawRepresentable", "Sendable", "Span", "Task", "TaskLocal", "UInt8", "UTF8", "UTF8Span", "Void":
            return "Swift.\(name)"
        default:
            return name
        }
    }

    func conformance(_ name: String) -> String {
        name == "@unchecked Sendable" ? "@unchecked \(self["Sendable"])" : self[name]
    }

    func nativeType(for name: String) -> String? {
        switch name {
        case "Boolean": self["Bool"]
        case "Float": self["Double"]
        case "String", "Int", "ID": name
        default: nil
        }
    }
}
