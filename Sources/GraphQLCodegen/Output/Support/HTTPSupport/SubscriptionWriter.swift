import Foundation

struct SubscriptionWriter: SupportOutput {
    let plan: HTTPGenerationPlan
    let configuration: Configuration
    let topLevelTypeNames: [SwiftTypeIdentifier] = []

    var source: String {
        """
        extension \(types[.urlSession]) {
            \(accessLevel)enum SubscriptionError: \(types[.error]) {
                case eventTooLarge(maximumByteCount: \(types[.int]))
                case invalidContentType(\(types[.string])?)
                case invalidMaximumBufferedResultCount(\(types[.int]))
                case invalidMaximumEventByteCount(\(types[.int]))
                case invalidMaximumLineByteCount(\(types[.int]))
                case invalidUTF8
                case lineTooLarge(maximumByteCount: \(types[.int]))
                case missingCompleteEvent
                case resultBufferOverflow(maximumBufferedResultCount: \(types[.int]))
            }

            /// Initiates an event stream using a GraphQL subscription.
            /// This implementation assumes your server uses the "GraphQL over Server-Sent Events" spec:
            /// https://github.com/graphql/graphql-over-http/blob/main/rfcs/GraphQLOverSSE.md#distinct-connections-mode\(automaticPersistedOperationSubscriptionDocumentation())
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
            \(accessLevel)func subscribe<Subscription: GraphQLSubscription>(
                _ request: GraphQLRequest<Subscription>,
                decoder: @escaping @Sendable (Subscription, \(types[.data])) throws -> GraphQLResponse<Subscription.Data> = GraphQLRequest<Subscription>.defaultDecoder,
                maximumEventByteCount: \(types[.int]) = 1_048_576,
                maximumLineByteCount: \(types[.int]) = 1_052_672,
                maximumBufferedResultCount: \(types[.int]) = 16
            ) async throws -> \(types[.asyncThrowingStream])<GraphQLResponse<Subscription.Data>.ExecutionResult, \(types[.error])> {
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
                guard let httpResponse = response as? \(types[.httpURLResponse]) else {
                    throw HTTPError.invalidType(response)
                }
                guard (200..<300).contains(httpResponse.statusCode) else {
                    throw HTTPError.badSubscriptionResponse(httpResponse)
                }
                guard response.mimeType?.caseInsensitiveCompare("text/event-stream") == .orderedSame else {
                    throw SubscriptionError.invalidContentType(response.mimeType)
                }
                let operation = request.operation
                return \(types[.asyncThrowingStream])(
                    bufferingPolicy: .bufferingOldest(maximumBufferedResultCount)
                ) { continuation in
                    let task = \(types[.task]) {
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
                case next(\(types[.data]))
                case complete
            }

            private enum ServerSentEventName {
                case complete
                case next
                case other
            }

            private struct ServerSentEventAccumulator {
                private let colon: \(types[.uint8]) = 0x3A
                private let dataFieldSeparator: \(types[.uint8]) = 0x0A
                private let space: \(types[.uint8]) = 0x20
                private var data = \(types[.data])()
                private var hasDataField = false
                private var isFirstLine = true
                private var name = ServerSentEventName.other

                mutating func consume(
                    _ line: \(types[.utf8Span]),
                    maximumByteCount: \(types[.int])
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

                    let field: \(types[.span])<\(types[.uint8])>
                    let value: \(types[.span])<\(types[.uint8])>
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
                    _ bytes: \(types[.span])<\(types[.uint8])>,
                    _ expected: \(types[.string]).UTF8View
                ) -> \(types[.bool]) {
                    bytes.withUnsafeBufferPointer { buffer in
                        buffer.elementsEqual(expected)
                    }
                }

                private mutating func reset() {
                    data.removeAll(keepingCapacity: true)
                    hasDataField = false
                    name = .other
                }

                private func startsWithByteOrderMark(_ bytes: \(types[.span])<\(types[.uint8])>) -> \(types[.bool]) {
                    bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF
                }
            }

            /// Preserves empty lines because Foundation's `AsyncLineSequence` omits them and SSE uses them as event
            /// delimiters.
            private struct ServerSentEventLineBuffer {
                private let carriageReturn: \(types[.uint8]) = 0x0D
                private let lineFeed: \(types[.uint8]) = 0x0A
                private let maximumByteCount: \(types[.int])
                private var buffer: [\(types[.uint8])] = []
                private var previousByteWasCarriageReturn = false

                init(maximumByteCount: \(types[.int])) {
                    self.maximumByteCount = maximumByteCount
                }

                mutating func append(_ byte: \(types[.uint8])) throws -> \(types[.bool]) {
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
                    _ body: (\(types[.utf8Span])) throws -> Result
                ) throws -> Result {
                    defer { buffer.removeAll(keepingCapacity: true) }
                    let line: \(types[.utf8Span])
                    do {
                        line = try \(types[.utf8Span])(validating: buffer.span)
                    } catch {
                        throw SubscriptionError.invalidUTF8
                    }
                    return try body(line)
                }
            }
        }
        """
    }

    private func automaticPersistedOperationSubscriptionDocumentation() -> String {
        guard case .automatic = plan.persistence else { return "" }
        return """

            /// - Important: Automatic persisted operations are not supported for subscriptions. Subscription
            /// requests always include the full operation document.
        """
    }
}
