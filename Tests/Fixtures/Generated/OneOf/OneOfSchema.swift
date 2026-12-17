// @generated

enum SearchFilterInput: Swift::Encodable, Decodable, Hashable, Sendable {
    case name(String)
    @available(*, deprecated, message: "Use name.")
    indirect case search(SearchInput)

    @diagnose(DeprecatedDeclaration, as: ignored)
    init(from decoder: Decoder) throws {
        struct __InputKey: CodingKey {
            let stringValue: String
            let intValue: Int? = nil
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }
        let container = try decoder.container(keyedBy: __InputKey.self)
        let keys = container.allKeys
        guard keys.count == 1, let key = keys.first,
              let field = __CodingKeys(rawValue: key.stringValue) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected exactly one field for SearchFilterInput."
                )
            )
        }
        switch field {
        case .name:
            self = .name(try container.decode(String.self, forKey: key))
        case .search:
            self = .search(try container.decode(SearchInput.self, forKey: key))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: __CodingKeys.self)
        switch self {
        case .name(let value):
            try container.encode(value, forKey: .name)
        case .search(let value):
            try container.encode(value, forKey: .search)
        }
    }

    private enum __CodingKeys: String, CodingKey {
        case name
        case search
    }
}

enum SearchInput: Swift::Encodable, Decodable, Hashable, Sendable {
    case id(Int)
    @available(*, deprecated, message: "Use id.")
    case name(String)
    case tags([String])
    indirect case next(SearchInput)
    indirect case filter(SearchFilterInput)
    case CodingKeys(String)

    @diagnose(DeprecatedDeclaration, as: ignored)
    init(from decoder: Decoder) throws {
        struct __InputKey: CodingKey {
            let stringValue: String
            let intValue: Int? = nil
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }
        let container = try decoder.container(keyedBy: __InputKey.self)
        let keys = container.allKeys
        guard keys.count == 1, let key = keys.first,
              let field = __CodingKeys(rawValue: key.stringValue) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected exactly one field for SearchInput."
                )
            )
        }
        switch field {
        case .id:
            self = .id(try container.decode(Int.self, forKey: key))
        case .name:
            self = .name(try container.decode(String.self, forKey: key))
        case .tags:
            self = .tags(try container.decode([String].self, forKey: key))
        case .next:
            self = .next(try container.decode(SearchInput.self, forKey: key))
        case .filter:
            self = .filter(try container.decode(SearchFilterInput.self, forKey: key))
        case .CodingKeys:
            self = .CodingKeys(try container.decode(String.self, forKey: key))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: __CodingKeys.self)
        switch self {
        case .id(let value):
            try container.encode(value, forKey: .id)
        case .name(let value):
            try container.encode(value, forKey: .name)
        case .tags(let value):
            try container.encode(value, forKey: .tags)
        case .next(let value):
            try container.encode(value, forKey: .next)
        case .filter(let value):
            try container.encode(value, forKey: .filter)
        case .CodingKeys(let value):
            try container.encode(value, forKey: .CodingKeys)
        }
    }

    private enum __CodingKeys: String, CodingKey {
        case id
        case name
        case tags
        case next
        case filter
        case CodingKeys
    }
}
