enum StandardLibraryType: String {
    case array = "Array"
    case asyncThrowingStream = "AsyncThrowingStream"
    case bool = "Bool"
    case caseIterable = "CaseIterable"
    case codable = "Codable"
    case codingKey = "CodingKey"
    case codingUserInfoKey = "CodingUserInfoKey"
    case decodable = "Decodable"
    case decoder = "Decoder"
    case decodingError = "DecodingError"
    case double = "Double"
    case encodable = "Encodable"
    case encoder = "Encoder"
    case encodingError = "EncodingError"
    case equatable = "Equatable"
    case error = "Error"
    case hashable = "Hashable"
    case int = "Int"
    case int32 = "Int32"
    case keyedDecodingContainer = "KeyedDecodingContainer"
    case keyedEncodingContainer = "KeyedEncodingContainer"
    case never = "Never"
    case rawRepresentable = "RawRepresentable"
    case sendable = "Sendable"
    case span = "Span"
    case string = "String"
    case task = "Task"
    case taskLocal = "TaskLocal"
    case uint8 = "UInt8"
    case utf8 = "UTF8"
    case utf8Span = "UTF8Span"
    case void = "Void"

    case characterSet = "CharacterSet"
    case data = "Data"
    case httpURLResponse = "HTTPURLResponse"
    case jsonDecoder = "JSONDecoder"
    case jsonEncoder = "JSONEncoder"
    case url = "URL"
    case urlComponents = "URLComponents"
    case urlRequest = "URLRequest"
    case urlResponse = "URLResponse"
    case urlSession = "URLSession"

    case sha256 = "SHA256"

    var module: String {
        switch self {
        case .array, .asyncThrowingStream, .bool, .caseIterable, .codable, .codingKey, .codingUserInfoKey,
             .decodable, .decoder, .decodingError, .double, .encodable, .encoder, .encodingError, .equatable,
             .error, .hashable, .int, .int32, .keyedDecodingContainer, .keyedEncodingContainer, .never, .rawRepresentable,
             .sendable, .span, .string, .task, .taskLocal, .uint8, .utf8, .utf8Span, .void:
            "Swift"
        case .characterSet, .data, .httpURLResponse, .jsonDecoder, .jsonEncoder, .url, .urlComponents, .urlRequest,
             .urlResponse, .urlSession:
            "Foundation"
        case .sha256:
            "CryptoKit"
        }
    }
}
