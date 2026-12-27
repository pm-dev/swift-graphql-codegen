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
        self.variables = .init(
            state: state
        )
        self.extensions = extensions
    }

    struct Variables: Encodable, Sendable {

        let state: State
    }

    struct Data: Codable, Sendable, Hashable {
        let node: Node

        enum Node: Codable, Sendable, Hashable {
            case person(Person)
            case service(Service)
            case other(Other)

            var __typename: String {
                switch self {
                case .person(let value): value.__typename
                case .service(let value): value.__typename
                case .other(let value): value.__typename
                }
            }

            var __asPerson: __PersonFragment? {
                guard case .person(let value) = self else { return nil }
                return value.__asPerson
            }

            var __asEntityFields: EntityFields? {
                switch self {
                case .person(let value): value.__asEntityFields
                case .service(let value): value.__asEntityFields
                case .other: nil
                }
            }

            var __asService: __ServiceFragment? {
                guard case .service(let value) = self else { return nil }
                return value.__asService
            }

            struct Person: Codable, Sendable, Hashable {
                let id: ID
                let name: String
                let email: String

                var __typename: String { "Person" }
                var __asPerson: __PersonFragment { .init(id: id, name: name, email: email) }
                var __asEntityFields: EntityFields { .init(id: id, name: name) }
            }

            struct Service: Codable, Sendable, Hashable {
                let id: ID
                let name: String
                let purpose: String?
                let owner: String?

                var __typename: String { "Service" }
                var __asEntityFields: EntityFields { .init(id: id, name: name) }
                var __asService: __ServiceFragment { .init(id: id, name: name, purpose: purpose, owner: owner) }
            }

            struct Other: Codable, Sendable, Hashable {
                let __typename: String
            }
        }
    }
}

struct Person: Codable, Sendable, Hashable {
    let id: ID
    let name: String
    let email: String

    var __asEntityFields: EntityFields { .init(id: id, name: name) }
}

typealias __PersonFragment = Person

struct Service: Codable, Sendable, Hashable {
    let id: ID
    let name: String
    let purpose: String?
    let owner: String?

    var __asEntityFields: EntityFields { .init(id: id, name: name) }
}

typealias __ServiceFragment = Service

struct EntityFields: Codable, Sendable, Hashable {
    let id: ID
    let name: String
}

extension NodeQuery.Data.Node {
    private enum CodingKeys: CodingKey { case __typename }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .__typename) {
        case "Person": self = .person(try .init(from: decoder))
        case "Service": self = .service(try .init(from: decoder))
        default: self = .other(try .init(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .person(let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(value.__typename, forKey: .__typename)
            try value.encode(to: encoder)
        case .service(let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(value.__typename, forKey: .__typename)
            try value.encode(to: encoder)
        case .other(let value):
            try value.encode(to: encoder)
        }
    }
}
