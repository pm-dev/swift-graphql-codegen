// @generated

struct NodeQuery: GraphQLQuery {

    static let operationName: String? = "Node"

    static let document = #"""
    query Node($state: State!) {
      node(state: $state) {
        __typename
        ...person
        ...service
      }
    }
    fragment person on Person {
      ...entityFields
      email
    }
    fragment service on Service {
      ...entityFields
      purpose
      owner
    }
    fragment entityFields on Entity {
      id
      name
    }
    """#

    static let operationIdentifier = computeOperationIdentifier(for: document)

    let variables: Variables

    let extensions: [String: AnyEncodable]?

    init(
        state: State,
        extensions: [String: AnyEncodable]? = nil
    ) {
        self.variables = Variables(
            state: state
        )
        self.extensions = extensions
    }

    struct Variables: Encodable, Sendable {

        let state: State
    }

    struct Data: Decodable, Sendable, Hashable {

        let node: Node

        struct Node: Decodable, Sendable, Hashable {

            let __typename: String

            let __hasPerson: Bool

            let __hasEntityFields: Bool

            let id: ID?

            let name: String?

            let email: String?

            let __hasService: Bool

            let purpose: String?

            let owner: String?
        }
    }
}

struct Person: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var email: String
}

struct Service: Decodable, Sendable, Hashable {

    var id: ID

    var name: String

    var purpose: String?

    var owner: String?
}

struct EntityFields: Decodable, Sendable, Hashable {

    var id: ID

    var name: String
}

// MARK: - Fragment projections

extension NodeQuery.Data.Node {
    var __asPerson: Person? {
        guard __hasPerson else { return nil }
        func required<T>(_ value: T?) throws -> T {
            guard let value else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing field")) }
            return value
        }
        return try? .init(
            id: required(self.id),
            name: required(self.name),
            email: required(self.email)
        )
    }

    var __asEntityFields: EntityFields? {
        guard __hasEntityFields else { return nil }
        func required<T>(_ value: T?) throws -> T {
            guard let value else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing field")) }
            return value
        }
        return try? .init(
            id: required(self.id),
            name: required(self.name)
        )
    }

    var __asService: Service? {
        guard __hasService else { return nil }
        func required<T>(_ value: T?) throws -> T {
            guard let value else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Missing field")) }
            return value
        }
        return try? .init(
            id: required(self.id),
            name: required(self.name),
            purpose: self.purpose,
            owner: self.owner
        )
    }
}

extension Person {
    var __asEntityFields: EntityFields {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

extension Service {
    var __asEntityFields: EntityFields {
        return .init(
            id: self.id,
            name: self.name
        )
    }
}

// MARK: - Codable

extension NodeQuery.Data.Node {
    init(from decoder: Decoder) throws {
        enum CodingKeys: CodingKey {
            case __typename
            case id
            case name
            case email
            case purpose
            case owner
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.__typename = try container.decode(String.self, forKey: .__typename)
        self.id = try container.decodeIfPresent(ID.self, forKey: .id)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        self.email = try container.decodeIfPresent(String.self, forKey: .email)
        self.purpose = try container.decodeIfPresent(String.self, forKey: .purpose)
        self.owner = try container.decodeIfPresent(String.self, forKey: .owner)
        self.__hasPerson = __typename == "Person"
        self.__hasEntityFields = (__typename == "Person" || __typename == "Service")
        self.__hasService = __typename == "Service"
        if __hasPerson, __asPerson == nil { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing required fields for ...person")) }
        if __hasEntityFields, __asEntityFields == nil { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing required fields for ...entityFields")) }
        if __hasService, __asService == nil { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing required fields for ...service")) }
    }
}
