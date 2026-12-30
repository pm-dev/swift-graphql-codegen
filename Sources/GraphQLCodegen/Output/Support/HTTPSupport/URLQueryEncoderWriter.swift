struct URLQueryEncoderWriter: SupportOutput {
    let payload: RequestPayloadWriter
    let topLevelTypeNames = ["URLEncodedQueryItem", "URLQueryEncoder", "DefaultURLQueryEncoder"]
        .map { SwiftTypeIdentifier(swiftName: $0) }

    var configuration: Configuration { payload.configuration }

    var source: String {
        let items = payload.fields.map { $0.queryItem(types: types) }.joined(separator: "\n")
        let supportsPOSTRetry = payload.plan.retry == .method
        let requirement = supportsPOSTRetry ? """

            /// A matching POST encoder for automatic persisted query retries, or nil to retry with GET.
            var bodyEncoder: HTTPBodyEncoder? { get }
        """ : ""
        let implementations = supportsPOSTRetry ? """


        extension URLQueryEncoder {
            \(accessLevel)var bodyEncoder: HTTPBodyEncoder? { nil }
        }

        extension DefaultURLQueryEncoder {
            \(accessLevel)var bodyEncoder: HTTPBodyEncoder? { JSONBodyEncoder(jsonEncoder: jsonEncoder) }
        }
        """ : ""
        return """
        /// A name-value pair encoded using `application/x-www-form-urlencoded` rules.
        \(accessLevel)struct URLEncodedQueryItem: \(types[.sendable]) {
            /// The unencoded parameter name.
            \(accessLevel)let name: \(types[.string])

            /// The unencoded parameter value.
            \(accessLevel)let value: \(types[.string])

            \(accessLevel)init(name: \(types[.string]), value: \(types[.string])) {
                self.name = name
                self.value = value
            }

            var percentEncoded: \(types[.string]) {
                let allowedCharacters = \(types[.characterSet])(
                    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-._"
                )
                let name = name.addingPercentEncoding(withAllowedCharacters: allowedCharacters)!
                let value = value.addingPercentEncoding(withAllowedCharacters: allowedCharacters)!
                return (name + "=" + value).replacingOccurrences(of: "%20", with: "+")
            }
        }

        \(accessLevel)protocol URLQueryEncoder {
            func encode(_ payload: GraphQLRequestPayload) throws -> [URLEncodedQueryItem]\(requirement)
        }

        \(accessLevel)struct DefaultURLQueryEncoder: URLQueryEncoder {
            private let jsonEncoder: \(types[.jsonEncoder])

            \(accessLevel)init(jsonEncoder: \(types[.jsonEncoder]) = \(types[.jsonEncoder])()) {
                self.jsonEncoder = jsonEncoder
            }

            \(accessLevel)func encode(_ payload: GraphQLRequestPayload) throws -> [URLEncodedQueryItem] {
                var items = [URLEncodedQueryItem]()
        \(items.indented(by: 2))
                return items
            }
        }\(implementations)
        """
    }
}
