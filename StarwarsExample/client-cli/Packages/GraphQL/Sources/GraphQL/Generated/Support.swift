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

public protocol GraphQLOperation: Sendable {
    associatedtype Data: Decodable, Sendable
    static var operationName: String? { get }
    static var document: String { get }
    associatedtype Variables: Encodable, Sendable
    var variables: Variables { get }
    var requestVariables: AnyEncodable? { get }
    var extensions: [String: AnyEncodable]? { get }
}

public protocol GraphQLSingleResponseOperation: GraphQLOperation {
    /// Lowercase SHA-256 hex digest of the exact UTF-8 bytes of the operation document.
    static var operationIdentifier: String { get }
}

public protocol GraphQLQuery: GraphQLSingleResponseOperation {}

public protocol GraphQLMutation: GraphQLSingleResponseOperation {}

public protocol GraphQLSubscription: GraphQLOperation {}

extension GraphQLOperation {
    public var requestVariables: AnyEncodable? {
        let value: AnyEncodable = AnyEncodable(variables)
        return value
    }

    /// Decodes the JSON for this operation’s `Data` model.
    ///
    /// Use the original variable values to restore conditional fields and fragments.
    /// Clients with HTTP transport can use `GraphQLRequest.defaultDecoder` for a full response.
    ///
    /// - Parameters:
    ///   - data: The JSON object under the response’s `data` key or a saved encoding of that model.
    ///   - configureDecoder: Configures a fresh decoder before the operation supplies its decoding context.
    public func response(
        from data: Foundation.Data,
        configureDecoder: (JSONDecoder) -> Void = { _ in }
    ) throws -> Self.Data {
        try responseDecoder(configureDecoder).decode(Self.Data.self, from: data)
    }

    fileprivate func responseDecoder(_ configure: (JSONDecoder) -> Void = { _ in }) -> JSONDecoder {
        let decoder = JSONDecoder()
        configure(decoder)
        return decoder
    }
}

extension GraphQLOperation where Variables == Never? {
    public var requestVariables: AnyEncodable? { nil }
}

extension GraphQLSingleResponseOperation {
    public static func computeOperationIdentifier(for document: String) -> String {
        CryptoKit.SHA256.hash(data: Array(document.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

/// The GraphQL fields to send, with persistence already applied.
public struct GraphQLRequestPayload: Encodable {
    public let operationName: String?
    public let query: String?
    public let variables: AnyEncodable?
    public let extensions: [String: AnyEncodable]?

    enum Mode { case document, hashOnly, hashAndDocument }

    init<Operation: GraphQLSingleResponseOperation>(_ operation: Operation, mode: Mode) {
        self.operationName = Operation.operationName
        self.variables = operation.requestVariables
        if mode == .document {
            self.query = Operation.document
            self.extensions = operation.extensions
        } else {
            self.query = mode == .hashOnly ? nil : Operation.document
            var extensions = operation.extensions ?? [:]
            extensions["persistedQuery"] = AnyEncodable([
                "version": AnyEncodable(1),
                "sha256Hash": AnyEncodable(Operation.operationIdentifier)
            ])
            self.extensions = extensions
        }
    }

    init<Operation: GraphQLSubscription>(_ operation: Operation) {
        self.operationName = Operation.operationName
        self.variables = operation.requestVariables
        self.query = Operation.document
        self.extensions = operation.extensions
    }

    public func encode(to encoder: Encoder) throws {
        // String dictionary keys preserve GraphQL parameter names under JSON key conversion.
        var fields: [String: AnyEncodable] = [:]
        fields["operationName"] = AnyEncodable(operationName)
        fields["query"] = AnyEncodable(query)
        fields["variables"] = variables
        fields["extensions"] = AnyEncodable(extensions)
        var container = encoder.singleValueContainer()
        try container.encode(fields)
    }
}

public protocol HTTPBodyEncoder {
    var contentType: String { get }
    func encode(_ payload: GraphQLRequestPayload) throws -> Data
}

public struct JSONBodyEncoder: HTTPBodyEncoder {
    public let contentType = "application/json"
    private let jsonEncoder: JSONEncoder

    public init(jsonEncoder: JSONEncoder = JSONEncoder()) {
        self.jsonEncoder = jsonEncoder
    }

    public func encode(_ payload: GraphQLRequestPayload) throws -> Data {
        try jsonEncoder.encode(payload)
    }
}

/// Defaults conform to https://graphql.github.io/graphql-over-http/draft/
extension URLSession {
    public enum HTTPError: Error {
        case invalidType(URLResponse)
        case invalidContentType(String?)
        case badResponse(HTTPURLResponse, Data)
        case badSubscriptionResponse(HTTPURLResponse)
    }
    /// Executes a single-response GraphQL operation.
    /// - Parameters:
    ///   - request: The request containing the `URLRequest` to be performed.
    ///   - decoder: Decodes the full GraphQL response. Custom decoders must supply the
    ///     operation’s decoding context when its selections depend on directive variables.
    public func request<Operation: GraphQLSingleResponseOperation>(
        _ request: GraphQLRequest<Operation>,
        decoder: (Operation, Data) throws -> GraphQLResponse<Operation.Data> = GraphQLRequest<Operation>.defaultDecoder
    ) async throws -> GraphQLResponse<Operation.Data>.ExecutionResult {
        func execute(_ urlRequest: URLRequest) async throws -> GraphQLResponse<Operation.Data> {
            let (data, response) = try await data(for: urlRequest)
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
            return try decoder(request.operation, data)
        }

        var result = try await execute(request.urlRequest)
        if case .requestError(let error) = result,
           error.errors.contains(where: { error in
               if case .string("PERSISTED_QUERY_NOT_FOUND")? = error.extensions?["code"] {
                   return true
               }
               return error.message == "PersistedQueryNotFound"
           }),
           let retry = try request.persistedOperationRetry() {
            result = try await execute(retry)
        }
        switch result {
        case .executionResult(let executionResult): return executionResult
        case .requestError(let error): throw error
        }
    }
}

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

public protocol URLQueryEncoder {
    func encode(_ payload: GraphQLRequestPayload) throws -> [URLEncodedQueryItem]
}

public struct DefaultURLQueryEncoder: URLQueryEncoder {
    private let jsonEncoder: JSONEncoder
    fileprivate var bodyEncoder: JSONBodyEncoder { JSONBodyEncoder(jsonEncoder: jsonEncoder) }

    public init(jsonEncoder: JSONEncoder = JSONEncoder()) {
        self.jsonEncoder = jsonEncoder
    }

    public func encode(_ payload: GraphQLRequestPayload) throws -> [URLEncodedQueryItem] {
        var items = [URLEncodedQueryItem]()
        if let operationName = payload.operationName {
            items.append(URLEncodedQueryItem(name: "operationName", value: operationName))
        }
        if let query = payload.query {
            items.append(URLEncodedQueryItem(name: "query", value: query))
        }
        if let variables = payload.variables {
            items.append(URLEncodedQueryItem(name: "variables", value: String(decoding: try jsonEncoder.encode(variables), as: UTF8.self)))
        }
        if let extensions = payload.extensions {
            items.append(URLEncodedQueryItem(name: "extensions", value: String(decoding: try jsonEncoder.encode(extensions), as: UTF8.self)))
        }
        return items
    }
}

extension URLSession {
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
    ///   - decoder: Decodes each GraphQL response in the stream. Custom decoders must supply the
    ///     subscription’s decoding context when its selections depend on directive variables.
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
            throw HTTPError.badSubscriptionResponse(httpResponse)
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
                        guard case .next(let data) = event else {
                            continuation.finish()
                            return
                        }

                        let result = switch try decoder(operation, data) {
                        case .executionResult(let result): result
                        case .requestError(let error): throw error
                        }

                        switch continuation.yield(result) {
                        case .enqueued: break
                        case .dropped:
                            throw SubscriptionError.resultBufferOverflow(
                                maximumBufferedResultCount: maximumBufferedResultCount
                            )
                        case .terminated: return
                        @unknown default: return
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

    private enum ServerSentEvent {
        case next(Data)
        case complete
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
                switch name {
                case .next: return hasDataField ? .next(data) : nil
                case .complete: return .complete
                case .other: return nil
                }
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

public struct GraphQLRequest<Operation: GraphQLOperation> {
    /// The encoded request. Use the initializer’s configure closure to customize the request before encoding.
    public let urlRequest: URLRequest
    public let operation: Operation

    private let retry: (request: URLRequest, method: Method)?

    public enum Method {
        case get(URLQueryEncoder = DefaultURLQueryEncoder())
        case post(HTTPBodyEncoder = JSONBodyEncoder())
    }

    public enum AutomaticPersistedOperations {
        case disabled

        /// By default, retry with the original encoder. The built-in GET encoder
        /// switches to POST with the same JSON settings to avoid long URLs.
        case enabled(retryWith: Method? = nil)

        fileprivate func retryMethod(for method: Method) -> Method? {
            switch self {
            case .disabled:
                return nil
            case .enabled(let retry?):
                return retry
            case .enabled(nil):
                if case .get(let encoder as DefaultURLQueryEncoder) = method {
                    return .post(encoder.bodyEncoder)
                }
                return method
            }
        }
    }

    public init(
        query: Operation,
        endpoint: URL,
        method: Method = .get(),
        automaticPersistedOperations: AutomaticPersistedOperations = .enabled(),
        accept: String = "application/graphql-response+json, application/json;q=0.9",
        configure: (inout URLRequest) throws -> Void = { _ in }
    ) throws where Operation: GraphQLQuery {
        try self.init(
            singleResponse: query,
            endpoint: endpoint,
            method: method,
            automaticPersistedOperations: automaticPersistedOperations,
            accept: accept,
            configure: configure
        )
    }

    public init(
        operation: Operation,
        endpoint: URL,
        bodyEncoder: HTTPBodyEncoder = JSONBodyEncoder(),
        automaticPersistedOperations: Bool = true,
        accept: String = "application/graphql-response+json, application/json;q=0.9",
        configure: (inout URLRequest) throws -> Void = { _ in }
    ) throws where Operation: GraphQLMutation {
        try self.init(
            singleResponse: operation,
            endpoint: endpoint,
            method: .post(bodyEncoder),
            automaticPersistedOperations: automaticPersistedOperations ? .enabled() : .disabled,
            accept: accept,
            configure: configure
        )
    }

    private init(
        singleResponse: Operation,
        endpoint: URL,
        method: Method,
        automaticPersistedOperations: AutomaticPersistedOperations,
        accept: String,
        configure: (inout URLRequest) throws -> Void
    ) throws where Operation: GraphQLSingleResponseOperation {
        self.operation = singleResponse
        var request = URLRequest(url: endpoint)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        try configure(&request)
        self.retry = automaticPersistedOperations.retryMethod(for: method).map { (request, $0) }
        let payload = GraphQLRequestPayload(singleResponse, mode: retry == nil ? .document : .hashOnly)
        try Self.encode(payload, using: method, into: &request)
        self.urlRequest = request
    }

    public init(
        subscription: Operation,
        endpoint: URL,
        method: Method = .get(),
        configure: (inout URLRequest) throws -> Void = { _ in }
    ) throws where Operation: GraphQLSubscription {
        self.operation = subscription
        var request = URLRequest(url: endpoint)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        try configure(&request)
        self.retry = nil
        let payload = GraphQLRequestPayload(subscription)
        try Self.encode(payload, using: method, into: &request)
        self.urlRequest = request
    }

    func persistedOperationRetry() throws -> URLRequest? where Operation: GraphQLSingleResponseOperation {
        guard let retry else { return nil }
        let payload = GraphQLRequestPayload(operation, mode: .hashAndDocument)
        var request = retry.request
        try Self.encode(payload, using: retry.method, into: &request)
        return request
    }

    private static func encode(
        _ payload: GraphQLRequestPayload,
        using method: Method,
        into request: inout URLRequest
    ) throws {
        switch method {
        case .get(let queryEncoder):
            guard let endpoint = request.url,
                  var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
                throw URLError(.badURL)
            }
            let query = try queryEncoder.encode(payload).map(\.percentEncoded).joined(separator: "&")
            if let existing = components.percentEncodedQuery, !existing.isEmpty {
                components.percentEncodedQuery = existing + "&" + query
            } else {
                components.percentEncodedQuery = query
            }
            guard let encodedURL = components.url else { throw URLError(.badURL) }
            request.url = encodedURL
            request.httpMethod = "GET"
            request.httpBody = nil
            request.setValue(nil, forHTTPHeaderField: "Content-Type")
        case .post(let bodyEncoder):
            request.httpMethod = "POST"
            request.httpBody = try bodyEncoder.encode(payload)
            request.setValue(bodyEncoder.contentType, forHTTPHeaderField: "Content-Type")
        }
    }

    /// Decodes a full GraphQL response, including any errors and extensions.
    /// For the `data` object alone, use the operation’s `response(from:configureDecoder:)`.
    public static var defaultDecoder: @Sendable (Operation, Data) throws -> GraphQLResponse<Operation.Data> {
        { operation, data in
            try operation.responseDecoder().decode(GraphQLResponse<Operation.Data>.self, from: data)
        }
    }
}
