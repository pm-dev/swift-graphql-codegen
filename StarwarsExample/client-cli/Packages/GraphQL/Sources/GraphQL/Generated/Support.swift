// @generated
import CryptoKit
import Foundation

public struct AnyEncodable: Encodable, Sendable {
    private let encoder: @Sendable (Encoder) throws -> Void
    public init<T: Encodable & Sendable>(_ value: T) {
        self.encoder = { encoder in
            var container = encoder.singleValueContainer()
            try container.encode(value)
        }
    }
    public init?<T: Encodable & Sendable>(_ value: T?) {
        guard let value else { return nil }
        self.init(value)
    }
    public func encode(to encoder: Encoder) throws {
        try self.encoder(encoder)
    }
}

public enum GraphQLEnum<T> where T: RawRepresentable, T.RawValue == String {
    case known(T)
    case unknown(String)
}

extension GraphQLEnum: Equatable where T: Equatable {}
extension GraphQLEnum: Hashable where T: Hashable {}
extension GraphQLEnum: Sendable where T: Sendable {}

extension GraphQLEnum: Codable {
    public init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        if let value = T(rawValue: rawValue) {
            self = .known(value)
        } else {
            self = .unknown(rawValue)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .known(let value): try container.encode(value.rawValue)
        case .unknown(let rawValue): try container.encode(rawValue)
        }
    }
}

/// https://spec.graphql.org/September2026/#sec-Errors
public struct GraphQLError: Decodable, Sendable {
    public struct Location: Decodable, Sendable {
        public let line: Int
        public let column: Int
    }

    public enum PathSegment: Decodable, Sendable {
        case listIndex(Int)
        case field(String)

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let stringValue = try? container.decode(String.self) {
                self = .field(stringValue)
            } else if let intValue = try? container.decode(Int.self), intValue >= 0 {
                self = .listIndex(intValue)
            } else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: """
                    Path segments that represent fields should be strings, and path segments that represent list indices should be non-negative integers.
                    """
                )
            }
        }
    }

    public let message: String
    public let locations: [Location]?
    public let path: [PathSegment]?
    public let extensions: [String: JSONValue]?
}

public enum GraphQLHasDefault<T> {
    case useDefault
    case value(T)
}

extension GraphQLHasDefault: Equatable where T: Equatable {}
extension GraphQLHasDefault: Hashable where T: Hashable {}
extension GraphQLHasDefault: Sendable where T: Sendable {}

extension GraphQLHasDefault: Encodable where T: Encodable {
    public func encode(to encoder: Encoder) throws {
        switch self {
        case .useDefault:
            throw EncodingError.invalidValue(
                self,
                EncodingError.Context(
                    codingPath: encoder.codingPath,
                    debugDescription: "GraphQLHasDefault.useDefault must be encoded from a keyed container."
                )
            )
        case .value(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        }
    }
}

extension KeyedEncodingContainer {
    public mutating func encode<T>(
        _ value: GraphQLHasDefault<T>,
        forKey key: Key
    ) throws where T: Encodable {
        switch value {
        case .useDefault: break
        case .value(let value): try encode(value, forKey: key)
        }
    }
}

extension GraphQLHasDefault: Decodable where T: Decodable {
    public init(from decoder: Decoder) throws {
        self = .value(try decoder.singleValueContainer().decode(T.self))
    }
}

extension KeyedDecodingContainer {
    public func decode<T>(
        _ type: GraphQLHasDefault<T>.Type,
        forKey key: Key
    ) throws -> GraphQLHasDefault<T> where T: Decodable {
        guard contains(key) else { return .useDefault }
        return .value(try decode(T.self, forKey: key))
    }
}

public enum GraphQLNullable<T> {
    case null
    case value(T)
}

extension GraphQLNullable: Equatable where T: Equatable {}
extension GraphQLNullable: Hashable where T: Hashable {}
extension GraphQLNullable: Sendable where T: Sendable {}

extension GraphQLNullable: Encodable where T: Encodable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .value(let t): try container.encode(t)
        }
    }
}

extension GraphQLNullable: Decodable where T: Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = container.decodeNil() ? .null : .value(try container.decode(T.self))
    }
}

extension KeyedDecodingContainer {
    public func decodeIfPresent<T>(
        _ type: GraphQLNullable<T>.Type,
        forKey key: Key
    ) throws -> GraphQLNullable<T>? where T: Decodable {
        guard contains(key) else { return nil }
        return try decode(type, forKey: key)
    }
}

public enum GraphQLResponse<Data>: Decodable, Sendable where Data: Decodable, Data: Sendable {
    public struct ExecutionResult: Sendable {
        public enum Outcome: Sendable {
            case success(Data)
            case partial(Data, errors: [GraphQLError])
            case failure(errors: [GraphQLError])
        }

        public let outcome: Outcome
        public let extensions: [String: JSONValue]?

        public var data: Data? {
            switch outcome {
            case .success(let data), .partial(let data, _): data
            case .failure: nil
            }
        }

        public var errors: [GraphQLError]? {
            switch outcome {
            case .success: nil
            case .partial(_, let errors), .failure(let errors): errors
            }
        }
    }

    public struct RequestError: Error, Sendable {
        public let errors: [GraphQLError]
        public let extensions: [String: JSONValue]?
    }

    case executionResult(ExecutionResult)
    case requestError(RequestError)

    private enum CodingKeys: String, CodingKey {
        case data
        case errors
        case extensions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let errors = try container.decodeIfPresent([GraphQLError].self, forKey: .errors) ?? []
        let extensions = try container.decodeIfPresent([String: JSONValue].self, forKey: .extensions)
        let outcome: ExecutionResult.Outcome
        if let data = try container.decodeIfPresent(Data.self, forKey: .data) {
            outcome = errors.isEmpty ? .success(data) : .partial(data, errors: errors)
        } else {
            guard !errors.isEmpty else {
                throw DecodingError.dataCorruptedError(
                    forKey: .errors,
                    in: container,
                    debugDescription: "A response with null or missing data requires a non-empty list of errors."
                )
            }
            guard container.contains(.data) else {
                self = .requestError(RequestError(errors: errors, extensions: extensions))
                return
            }
            outcome = .failure(errors: errors)
        }
        self = .executionResult(ExecutionResult(outcome: outcome, extensions: extensions))
    }
}

public enum JSONValue: Decodable, Sendable {
    case map([String: JSONValue])
    case list([JSONValue])
    case null
    case string(String)
    case number(Double)
    case boolean(Bool)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else if let doubleValue = try? container.decode(Double.self) {
            self = .number(doubleValue)
        } else if let boolValue = try? container.decode(Bool.self) {
            self = .boolean(boolValue)
        } else if let arrayValue = try? container.decode([JSONValue].self) {
            self = .list(arrayValue)
        } else if let dictionaryValue = try? container.decode([String: JSONValue].self) {
            self = .map(dictionaryValue)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }
}

/// A URLQueryEncoder that encodes an operation into `URLEncodedQueryItem`s
/// using the spec described at:
/// https://graphql.github.io/graphql-over-http/draft/#sec-GET
public struct DefaultURLQueryEncoder: URLQueryEncoder {
    private let jsonEncoder: JSONEncoder

    public init(jsonEncoder: JSONEncoder = JSONEncoder()) {
        self.jsonEncoder = jsonEncoder
    }

    public func encode<Operation: GraphQLOperation>(
        operation: Operation,
        automaticPersistedOperationPhase: AutomaticPersistedOperationPhase?
    ) throws -> [URLEncodedQueryItem] {
        try .from(
            Body(
                operation: operation,
                automaticPersistedOperationPhase: automaticPersistedOperationPhase
            ),
            jsonEncoder: jsonEncoder
        )
    }
}

private extension [URLEncodedQueryItem] {
    static func from(_ body: Body, jsonEncoder: JSONEncoder) throws -> Self {
        var items = [URLEncodedQueryItem]()
        if let operationName = body.operationName {
            items.append(URLEncodedQueryItem(name: "operationName", value: operationName))
        }
        if let query = body.query {
            items.append(URLEncodedQueryItem(name: "query", value: query))
        }
        if let variables = body.variables {
            items.append(
                URLEncodedQueryItem(
                    name: "variables",
                    value: String(decoding: try jsonEncoder.encode(variables), as: UTF8.self)
                )
            )
        }
        if let extensions = body.extensions {
            items.append(
                URLEncodedQueryItem(
                    name: "extensions",
                    value: String(decoding: try jsonEncoder.encode(extensions), as: UTF8.self)
                )
            )
        }
        return items
    }
}

/// A HTTPBodyEncoder that encodes an operation into json formatted data
/// as specified by the spec:
/// https://graphql.github.io/graphql-over-http/draft/#sec-POST
public struct JSONBodyEncoder: HTTPBodyEncoder {
    private let jsonEncoder: JSONEncoder

    public init(jsonEncoder: JSONEncoder = JSONEncoder()) {
        self.jsonEncoder = jsonEncoder
    }

    public let contentType = "application/json"
    public func encode<Operation: GraphQLOperation>(
        operation: Operation,
        automaticPersistedOperationPhase: AutomaticPersistedOperationPhase?
    ) throws -> Data {
        try jsonEncoder.encode(
            Body(
                operation: operation,
                automaticPersistedOperationPhase: automaticPersistedOperationPhase
            )
        )
    }
}

private struct Body: Encodable {
    let operationName: String?
    let query: String?
    let variables: AnyEncodable?
    let extensions: [String: AnyEncodable]?

    init<Operation: GraphQLOperation>(
        operation: Operation,
        automaticPersistedOperationPhase: AutomaticPersistedOperationPhase?
    ) {
        var extensions = operation.extensions
        if automaticPersistedOperationPhase != nil {
            var persistedExtensions = extensions ?? [:]
            persistedExtensions["persistedQuery"] = AnyEncodable([
                "version": AnyEncodable(1),
                "sha256Hash": AnyEncodable(Operation.operationIdentifier)
            ])
            extensions = persistedExtensions
        }
        self.operationName = Operation.operationName
        self.query = automaticPersistedOperationPhase == .initialRequestWithHash ? nil : Operation.document
        self.variables = operation.requestVariables
        self.extensions = extensions
    }
}

/// A `GraphQLOperation` represents a GraphQL document containing a single operation.
public protocol GraphQLOperation: Sendable {

    /// The optional name of the operation.
    /// https://spec.graphql.org/September2026/#sec-Execution
    static var operationName: String? { get }

    /// The executable string operated on by a GraphQL service, containing
    /// an operation definition and zero or more fragment definitions.
    /// https://spec.graphql.org/September2026/#sec-Document
    static var document: String { get }

    /// The SHA-256 hash of the UTF-8 bytes of the operation document.
    static var operationIdentifier: String { get }

    /// The parameterized variables to execute the operation with.
    /// https://spec.graphql.org/September2026/#sec-Language.Variables
    var variables: Variables { get }

    /// The operation's variables erased for request encoding.
    /// Variable-free operations return `nil` so request encoders omit them.
    var requestVariables: AnyEncodable? { get }

    /// Metadata associated with the operation to include in the request.
    var extensions: [String: AnyEncodable]? { get }

    associatedtype Variables: Encodable, Sendable
    associatedtype Data: Decodable, Sendable
}

extension GraphQLOperation {
    /// Handwritten operations hash on access. Generated operations cache this value in a static let.
    public static var operationIdentifier: String {
        computeOperationIdentifier()
    }

    public static func computeOperationIdentifier() -> String {
        let digits = Array("0123456789abcdef")
        let characters = SHA256.hash(data: Array(document.utf8)).flatMap { byte in
            [digits[Int(byte >> 4)], digits[Int(byte & 0x0f)]]
        }
        return String(characters)
    }

    public var requestVariables: AnyEncodable? {
        let requestVariables: AnyEncodable = AnyEncodable(variables)
        return requestVariables
    }
}

extension GraphQLOperation where Variables == Never? {
    public var requestVariables: AnyEncodable? { nil }
}

/// A `GraphQLSingleResponseOperation` produces one response and can be executed with `URLSession.request`.
/// Queries and mutations have this capability; subscriptions produce a stream instead.
public protocol GraphQLSingleResponseOperation: GraphQLOperation {}

public protocol GraphQLQuery: GraphQLSingleResponseOperation {}

public protocol GraphQLMutation: GraphQLSingleResponseOperation {}

public protocol GraphQLSubscription: GraphQLOperation {}

/// A name-value pair encoded using `application/x-www-form-urlencoded` rules.
public struct URLEncodedQueryItem: Sendable {
    /// The unencoded parameter name.
    public let name: String

    /// The unencoded parameter value.
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }

    var percentEncoded: String {
        let allowedCharacters = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-._"
        )
        let name = name.addingPercentEncoding(withAllowedCharacters: allowedCharacters)!
        let value = value.addingPercentEncoding(withAllowedCharacters: allowedCharacters)!
        return (name + "=" + value).replacingOccurrences(of: "%20", with: "+")
    }
}

/// A `URLQueryEncoder` converts a GraphQL operation into `URLEncodedQueryItem`s for a GET request.
public protocol URLQueryEncoder {

    /// Encodes an operation for a GET request.
    /// - Parameters:
    ///   operation: The operation to encode.
    ///   automaticPersistedOperationPhase: The request phase of the automatic persisted operation.
    ///   Pass a `nil` value to indicate persisted operations are not enabled and the operation document
    ///   should always be sent.
    /// - Returns: An array of `URLEncodedQueryItem`s to be used as the URL's query component.
    func encode<Operation: GraphQLOperation>(
        operation: Operation,
        automaticPersistedOperationPhase: AutomaticPersistedOperationPhase?
    ) throws -> [URLEncodedQueryItem]
}

/// A `HTTPBodyEncoder` converts a GraphQL operation into the data to be set as the HTTP body
/// of a POST request.
public protocol HTTPBodyEncoder {

    /// The value to set as the POST request's "content-type" header.
    var contentType: String { get }

    /// Encodes an operation into body data for a POST request.
    /// - Parameters:
    ///   operation: The GraphQL operation to encode.
    ///   automaticPersistedOperationPhase: The request phase of the automatic persisted operation.
    ///   Pass a `nil` value to indicate persisted operations are not enabled and the operation document
    ///   should always be sent.
    /// - Returns: The encoded data to be set as the HTTP body of the POST request.
    func encode<Operation: GraphQLOperation>(
        operation: Operation,
        automaticPersistedOperationPhase: AutomaticPersistedOperationPhase?
    ) throws -> Data
}

/// Indicates which phase of Automatic Persisted Operations the request is for.
public enum AutomaticPersistedOperationPhase {

    /// This phase indicates encoders should encode an operation's hash instead of the document
    /// text.
    case initialRequestWithHash

    /// This phase indicates encoders should encode an operation's document text as well as its hash, because
    /// the document's hash was not previously found by the server.
    case persistRequestWithDocument
}

/// Defaults conform to https://graphql.github.io/graphql-over-http/draft/
extension URLSession {
    public enum HTTPError: Error {
        case invalidType(URLResponse)
        case invalidContentType(String?)
        case badResponse(HTTPURLResponse, Data?)
    }

    /// Executes a single-response GraphQL operation.
    /// - Parameters:
    ///   - request: The request containing the `URLRequest` to be performed.
    ///   - decoder: The function used to decode response data for the operation.
    public func request<Operation: GraphQLSingleResponseOperation>(
        _ request: GraphQLRequest<Operation>,
        decoder: (Operation, Data) throws -> GraphQLResponse<Operation.Data> = GraphQLRequest<Operation>.defaultDecoder
    ) async throws -> GraphQLResponse<Operation.Data>.ExecutionResult {
        let (data, response) = try await data(for: request.urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPError.invalidType(response)
        }
        let contentType = httpResponse.value(forHTTPHeaderField: "content-type")
        let mediaType = contentType?.split(separator: ";", maxSplits: 1).first.map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        let isGraphQLResponse = mediaType?.caseInsensitiveCompare(
            "application/graphql-response+json"
        ) == .orderedSame
        let isJSONResponse = mediaType?.caseInsensitiveCompare("application/json") == .orderedSame
        guard isGraphQLResponse || isJSONResponse else {
            throw HTTPError.invalidContentType(contentType)
        }
        guard isGraphQLResponse || (200..<300).contains(httpResponse.statusCode) else {
            throw HTTPError.badResponse(httpResponse, data)
        }
        switch try decoder(request.operation, data) {
        case .executionResult(let executionResult): return executionResult
        case .requestError(let requestError):
            let containsPersistedQueryNotFound = requestError.errors.contains { error in
                if case .string("PERSISTED_QUERY_NOT_FOUND")? = error.extensions?["code"] {
                    return true
                }
                return error.message == "PersistedQueryNotFound"
            }
            if containsPersistedQueryNotFound,
               let retry = request.persistedOperationRetry {
                return try await self.request(
                    try request.updated(for: retry),
                    decoder: decoder
                )
            }
            throw requestError
        }
    }

    public enum SubscriptionError: Error {
        case eventTooLarge(maximumByteCount: Int)
        case invalidContentType(String?)
        case invalidMaximumBufferedResultCount(Int)
        case invalidMaximumEventByteCount(Int)
        case invalidMaximumLineByteCount(Int)
        case invalidUTF8
        case lineTooLarge(maximumByteCount: Int)
        case missingCompleteEvent
        case resultBufferOverflow(maximumBufferedResultCount: Int)
    }

    /// Initiates an event stream using a GraphQL subscription.
    /// This implementation assumes your server uses the "GraphQL over Server-Sent Events" spec:
    /// https://github.com/graphql/graphql-over-http/blob/main/rfcs/GraphQLOverSSE.md#distinct-connections-mode
    /// - Important: Automatic persisted operations are not supported for subscriptions. Subscription
    /// requests always include the full operation document.
    ///
    /// Lines, complete event payloads, and decoded results waiting for the consumer are bounded independently.
    /// - Important: This API requires version 26 or newer of macOS, iOS, tvOS, watchOS, or visionOS.
    /// - Parameters:
    ///   - request: The request containing the `URLRequest` to be performed. The `URLRequest` must have
    ///   `text/event-stream` set in the "accept" header.
    ///   - decoder: The function used to decode response data for the subscription.
    ///   - maximumEventByteCount: The largest combined payload allowed across an event's `data` fields.
    ///   - maximumLineByteCount: The largest SSE line allowed, excluding its terminator. The default provides
    ///   framing headroom beyond `maximumEventByteCount` for a payload sent on one `data` line.
    ///   - maximumBufferedResultCount: The number of decoded results that may wait for the stream consumer.
    public func subscribe<Subscription: GraphQLSubscription>(
        _ request: GraphQLRequest<Subscription>,
        decoder: @escaping @Sendable (Subscription, Data) throws -> GraphQLResponse<Subscription.Data> = GraphQLRequest<Subscription>.defaultDecoder,
        maximumEventByteCount: Int = 1_048_576,
        maximumLineByteCount: Int = 1_052_672,
        maximumBufferedResultCount: Int = 16
    ) async throws -> AsyncThrowingStream<GraphQLResponse<Subscription.Data>.ExecutionResult, Error> {
        guard maximumEventByteCount > 0 else {
            throw SubscriptionError.invalidMaximumEventByteCount(maximumEventByteCount)
        }
        guard maximumLineByteCount > 0 else {
            throw SubscriptionError.invalidMaximumLineByteCount(maximumLineByteCount)
        }
        guard maximumBufferedResultCount > 0 else {
            throw SubscriptionError.invalidMaximumBufferedResultCount(maximumBufferedResultCount)
        }
        let (asyncBytes, response) = try await bytes(for: request.urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPError.invalidType(response)
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw HTTPError.badResponse(httpResponse, nil)
        }
        guard response.mimeType?.caseInsensitiveCompare("text/event-stream") == .orderedSame else {
            throw SubscriptionError.invalidContentType(response.mimeType)
        }
        let operation = request.operation
        return AsyncThrowingStream(
            bufferingPolicy: .bufferingOldest(maximumBufferedResultCount)
        ) { continuation in
            let task = Task {
                do {
                    var accumulator = ServerSentEventAccumulator()
                    var lineBuffer = ServerSentEventLineBuffer(
                        maximumByteCount: maximumLineByteCount
                    )
                    for try await byte in asyncBytes {
                        guard try lineBuffer.append(byte) else { continue }
                        let event = try lineBuffer.consumeLine { line in
                            try accumulator.consume(
                                line,
                                maximumByteCount: maximumEventByteCount
                            )
                        }
                        guard let event else { continue }
                        switch event.name {
                        case .next:
                            switch try decoder(operation, event.data) {
                            case .executionResult(let executionResult):
                                switch continuation.yield(executionResult) {
                                case .enqueued: break
                                case .dropped:
                                    throw SubscriptionError.resultBufferOverflow(
                                        maximumBufferedResultCount: maximumBufferedResultCount
                                    )
                                case .terminated: return
                                @unknown default: return
                                }
                            case .requestError(let requestError): throw requestError
                        }
                        case .complete:
                            continuation.finish()
                            return
                        case .other: continue
                        }
                    }
                    throw SubscriptionError.missingCompleteEvent
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private struct ServerSentEvent {
        let data: Data
        let name: ServerSentEventName
    }

    private enum ServerSentEventName {
        case complete
        case next
        case other
    }

    private struct ServerSentEventAccumulator {
        private let colon: UInt8 = 0x3A
        private let dataFieldSeparator: UInt8 = 0x0A
        private let space: UInt8 = 0x20
        private var data = Data()
        private var hasDataField = false
        private var isFirstLine = true
        private var name = ServerSentEventName.other

        mutating func consume(
            _ line: UTF8Span,
            maximumByteCount: Int
        ) throws -> ServerSentEvent? {
            var bytes = line.span
            if isFirstLine {
                isFirstLine = false
                if startsWithByteOrderMark(bytes) {
                    bytes = bytes.extracting(droppingFirst: 3)
                }
            }
            guard !bytes.isEmpty else {
                defer { reset() }
                guard hasDataField || name == .complete else { return nil }
                return ServerSentEvent(data: data, name: name)
            }
            guard bytes[0] != colon else { return nil }

            let field: Span<UInt8>
            let value: Span<UInt8>
            if let colonIndex = bytes.indices.first(where: { bytes[$0] == colon }) {
                field = bytes.extracting(0..<colonIndex)
                var valueStartIndex = colonIndex + 1
                if valueStartIndex < bytes.count, bytes[valueStartIndex] == space {
                    valueStartIndex += 1
                }
                value = bytes.extracting(valueStartIndex..<bytes.count)
            } else {
                field = bytes
                value = bytes.extracting(bytes.count..<bytes.count)
            }

            if matches(field, "data".utf8) {
                let separatorByteCount = hasDataField ? 1 : 0
                guard data.count <= maximumByteCount - separatorByteCount else {
                    throw SubscriptionError.eventTooLarge(maximumByteCount: maximumByteCount)
                }
                let remainingByteCount = maximumByteCount - separatorByteCount - data.count
                guard value.count <= remainingByteCount else {
                    throw SubscriptionError.eventTooLarge(maximumByteCount: maximumByteCount)
                }
                if hasDataField {
                    data.append(dataFieldSeparator)
                }
                value.withUnsafeBufferPointer { buffer in
                    data.append(contentsOf: buffer)
                }
                hasDataField = true
            } else if matches(field, "event".utf8) {
                if matches(value, "complete".utf8) {
                    name = .complete
                } else if matches(value, "next".utf8) {
                    name = .next
                } else {
                    name = .other
                }
            }
            return nil
        }

        private func matches(
            _ bytes: Span<UInt8>,
            _ expected: String.UTF8View
        ) -> Bool {
            bytes.withUnsafeBufferPointer { buffer in
                buffer.elementsEqual(expected)
            }
        }

        private mutating func reset() {
            data.removeAll(keepingCapacity: true)
            hasDataField = false
            name = .other
        }

        private func startsWithByteOrderMark(_ bytes: Span<UInt8>) -> Bool {
            bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF
        }
    }

    /// Preserves empty lines because Foundation's `AsyncLineSequence` omits them and SSE uses them as event
    /// delimiters.
    private struct ServerSentEventLineBuffer {
        private let carriageReturn: UInt8 = 0x0D
        private let lineFeed: UInt8 = 0x0A
        private let maximumByteCount: Int
        private var buffer: [UInt8] = []
        private var previousByteWasCarriageReturn = false

        init(maximumByteCount: Int) {
            self.maximumByteCount = maximumByteCount
        }

        mutating func append(_ byte: UInt8) throws -> Bool {
            if byte == lineFeed {
                if previousByteWasCarriageReturn {
                    previousByteWasCarriageReturn = false
                    return false
                }
                return true
            }
            previousByteWasCarriageReturn = false
            if byte == carriageReturn {
                previousByteWasCarriageReturn = true
                return true
            }
            guard buffer.count < maximumByteCount else {
                throw SubscriptionError.lineTooLarge(maximumByteCount: maximumByteCount)
            }
            buffer.append(byte)
            return false
        }

        mutating func consumeLine<Result>(
            _ body: (UTF8Span) throws -> Result
        ) throws -> Result {
            defer { buffer.removeAll(keepingCapacity: true) }
            let line: UTF8Span
            do {
                line = try UTF8Span(validating: buffer.span)
            } catch {
                throw SubscriptionError.invalidUTF8
            }
            return try body(line)
        }
    }
}

private extension URL {
    func appending(queryItems: [URLEncodedQueryItem]) -> URL {
        var components = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        let percentEncodedQuery = queryItems.map(\.percentEncoded).joined(separator: "&")
        if let existingQuery = components.percentEncodedQuery, !existingQuery.isEmpty {
            components.percentEncodedQuery = existingQuery + "&" + percentEncodedQuery
        } else {
            components.percentEncodedQuery = percentEncodedQuery
        }
        return components.url!
    }
}

enum PersistedOperationRetry {
    case GET(queryEncoder: URLQueryEncoder)
    case POST(bodyEncoder: HTTPBodyEncoder)
}

/// A `GraphQLRequest` represents a `URLRequest` for a GraphQL operation.
public struct GraphQLRequest<Operation: GraphQLOperation> {

    /// The `URLRequest` used to execute a GraphQL request. Callers may mutate this property
    /// after initialization to set authorization headers, timeouts, and other request options.
    public var urlRequest: URLRequest

    /// The GraphQL endpoint the request will be made to.
    public let endpoint: URL

    /// The GraphQL operation executed in the request.
    public let operation: Operation
    /// The retry configuration for an unknown persisted operation.
    let persistedOperationRetry: PersistedOperationRetry?

    private init(
        urlRequest: URLRequest,
        endpoint: URL,
        operation: Operation,
        persistedOperationRetry: PersistedOperationRetry?
    ) {
        self.urlRequest = urlRequest
        self.endpoint = endpoint
        self.operation = operation
        self.persistedOperationRetry = persistedOperationRetry
    }
}

extension GraphQLRequest {
    /// The decoding function used by default for an operation and its GraphQL response.
    public static var defaultDecoder: @Sendable (Operation, Data) throws -> GraphQLResponse<Operation.Data> {
        { _, data in try JSONDecoder().decode(GraphQLResponse<Operation.Data>.self, from: data) }
    }

    /// Returns a request updated to retry an unknown persisted operation with its full document.
    func updated(
        for retry: PersistedOperationRetry
    ) throws -> Self where Operation: GraphQLSingleResponseOperation {
        var urlRequest = urlRequest
        switch retry {
        case .GET(let queryEncoder):
            urlRequest.url = endpoint.appending(
                queryItems: try queryEncoder.encode(
                    operation: operation,
                    automaticPersistedOperationPhase: .persistRequestWithDocument
                )
            )
            urlRequest.httpMethod = "GET"
            urlRequest.httpBody = nil
            urlRequest.setValue(nil, forHTTPHeaderField: "content-type")
        case .POST(let bodyEncoder):
            urlRequest.url = endpoint
            urlRequest.httpMethod = "POST"
            urlRequest.httpBody = try bodyEncoder.encode(
                operation: operation,
                automaticPersistedOperationPhase: .persistRequestWithDocument
            )
            urlRequest.setValue(bodyEncoder.contentType, forHTTPHeaderField: "content-type")
        }
        return Self(
            urlRequest: urlRequest,
            endpoint: endpoint,
            operation: operation,
            persistedOperationRetry: nil
        )
    }

    /// Describes how the `GraphQLRequest` should encode a `GraphQLQuery` operation into its `URLRequest`
    public enum QueryStrategy {

        /// Describes how to retry an automatic persisted operation when its hash is not recognized.
        public enum AutomaticPersistedOperationRetryPolicy {

            /// Retries with the full document encoded in the URL query component.
            case GET(queryEncoder: URLQueryEncoder = DefaultURLQueryEncoder())

            /// Retries with the full document encoded in the HTTP body.
            case POST(bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder())

            var retry: PersistedOperationRetry {
                switch self {
                case .GET(let queryEncoder):
                    return .GET(queryEncoder: queryEncoder)
                case .POST(let bodyEncoder):
                    return .POST(bodyEncoder: bodyEncoder)
                }
            }
        }

        /// Instructs the request to be a GET request without support for automatic persisted queries
        case GET(queryEncoder: URLQueryEncoder = DefaultURLQueryEncoder())

        /// Instructs the request to be a POST request without support for automatic persisted queries
        case POST(bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder())

        /// Instructs the request to be a GET request, enabling automatic persisted queries
        case GETWithAutomaticPersistedOperations(
            queryEncoder: URLQueryEncoder = DefaultURLQueryEncoder(),
            retryPolicy: AutomaticPersistedOperationRetryPolicy = .POST()
        )

        /// Instructs the request to be a POST request, enabling automatic persisted queries.
        /// The retry policy must be selected explicitly.
        case POSTWithAutomaticPersistedOperations(
            bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder(),
            retryPolicy: AutomaticPersistedOperationRetryPolicy
        )
    }

    /// Initializes a new `GraphQLRequest` with a query operation
    /// - Parameters:
    ///   - query: The GraphQLQuery operation the request is for.
    ///   - endpoint: The GraphQL server endpoint.
    ///   - strategy: The option describing whether the request should be a GET or POST and whether
    ///   automatic persisted operations is enabled. By default `GET` is used
    ///   and automatic persisted operations is enabled. If the initial request results in a
    ///   "PersistedQueryNotFound" error, the configured retry policy sends the full query document.
    ///   - accept: The value to use in the "accept" header field. By default this is
    ///   "application/graphql-response+json, application/json;q=0.9". This field is required by the spec:
    ///   https://graphql.github.io/graphql-over-http/draft/#sec-Accept
    public init(
        query: Operation,
        endpoint: URL,
        strategy: QueryStrategy = .GETWithAutomaticPersistedOperations(),
        accept: String = "application/graphql-response+json, application/json;q=0.9"
    ) throws where Operation: GraphQLQuery {
        let persistedOperationRetry: PersistedOperationRetry?
        switch strategy {
        case .GET(let queryEncoder):
            persistedOperationRetry = nil
            let url = endpoint.appending(
                queryItems: try queryEncoder.encode(
                    operation: query,
                    automaticPersistedOperationPhase: nil
                )
            )
            self.urlRequest = URLRequest(url: url)
            self.urlRequest.httpMethod = "GET"
        case .POST(let bodyEncoder):
            persistedOperationRetry = nil
            self.urlRequest = URLRequest(url: endpoint)
            self.urlRequest.httpMethod = "POST"
            self.urlRequest.httpBody = try bodyEncoder.encode(
                operation: query,
                automaticPersistedOperationPhase: nil
            )
            self.urlRequest.setValue(bodyEncoder.contentType, forHTTPHeaderField: "content-type")
        case .GETWithAutomaticPersistedOperations(let queryEncoder, let retryPolicy):
            persistedOperationRetry = retryPolicy.retry
            let url = endpoint.appending(
                queryItems: try queryEncoder.encode(
                    operation: query,
                    automaticPersistedOperationPhase: .initialRequestWithHash
                )
            )
            self.urlRequest = URLRequest(url: url)
            self.urlRequest.httpMethod = "GET"
        case .POSTWithAutomaticPersistedOperations(let bodyEncoder, let retryPolicy):
            persistedOperationRetry = retryPolicy.retry
            self.urlRequest = URLRequest(url: endpoint)
            self.urlRequest.httpMethod = "POST"
            self.urlRequest.httpBody = try bodyEncoder.encode(
                operation: query,
                automaticPersistedOperationPhase: .initialRequestWithHash
            )
            self.urlRequest.setValue(bodyEncoder.contentType, forHTTPHeaderField: "content-type")
        }
        self.urlRequest.setValue(accept, forHTTPHeaderField: "accept")
        self.endpoint = endpoint
        self.operation = query
        self.persistedOperationRetry = persistedOperationRetry
    }

    /// Initializes a POST request for a single-response GraphQL operation.
    public init(
        operation: Operation,
        endpoint: URL,
        automaticPersistedOperations: Bool = true,
        bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder(),
        accept: String = "application/graphql-response+json, application/json;q=0.9"
    ) throws where Operation: GraphQLSingleResponseOperation {
        self.urlRequest = URLRequest(url: endpoint)
        self.urlRequest.httpMethod = "POST"
        self.urlRequest.httpBody = try bodyEncoder.encode(
            operation: operation,
            automaticPersistedOperationPhase: automaticPersistedOperations ? .initialRequestWithHash : nil
        )
        self.urlRequest.setValue(bodyEncoder.contentType, forHTTPHeaderField: "content-type")
        self.urlRequest.setValue(accept, forHTTPHeaderField: "accept")
        self.endpoint = endpoint
        self.operation = operation
        self.persistedOperationRetry = automaticPersistedOperations ? .POST(bodyEncoder: bodyEncoder) : nil
    }

    /// Describes how the `GraphQLRequest` should encode a `GraphQLSubscription` operation into its
    /// `URLRequest`.
    public enum SubscriptionStrategy {

        /// Instructs the request to be a GET request.
        case GET(queryEncoder: URLQueryEncoder = DefaultURLQueryEncoder())

        /// Instructs the request to be a POST request.
        case POST(bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder())
    }

    /// Initializes a new `GraphQLRequest` with a subscription operation
    /// - Parameters:
    ///   - subscription: The GraphQLSubscription operation the request is for.
    ///   - endpoint: The GraphQL server endpoint supporting GraphQL over Server-Sent Events.
    ///   - strategy: The option describing whether the request should be a GET or POST. `GET` by default.
    ///   Automatic persisted operations are unavailable because subscription fallback is not supported.
    public init(
        subscription: Operation,
        endpoint: URL,
        strategy: SubscriptionStrategy = .GET()
    ) throws where Operation: GraphQLSubscription {
        switch strategy {
        case .GET(let queryEncoder):
            let url = endpoint.appending(
                queryItems: try queryEncoder.encode(
                    operation: subscription,
                    automaticPersistedOperationPhase: nil
                )
            )
            self.urlRequest = URLRequest(url: url)
            self.urlRequest.httpMethod = "GET"
        case .POST(let bodyEncoder):
            self.urlRequest = URLRequest(url: endpoint)
            self.urlRequest.httpMethod = "POST"
            self.urlRequest.httpBody = try bodyEncoder.encode(
                operation: subscription,
                automaticPersistedOperationPhase: nil
            )
            self.urlRequest.setValue(bodyEncoder.contentType, forHTTPHeaderField: "content-type")
        }
        self.urlRequest.setValue("text/event-stream", forHTTPHeaderField: "accept")
        self.endpoint = endpoint
        self.operation = subscription
        self.persistedOperationRetry = nil
    }
}
