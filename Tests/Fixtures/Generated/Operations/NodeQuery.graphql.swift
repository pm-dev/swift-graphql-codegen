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

            func fragment(_: __PersonFragment.Key) -> __PersonFragment? {
                guard case .person(let value) = self else { return nil }
                return value.fragment(.person)
            }

            func fragment(_: EntityFields.Key) -> EntityFields? {
                switch self {
                case .person(let value): value.fragment(.entityFields)
                case .service(let value): value.fragment(.entityFields)
                case .other: nil
                }
            }

            func fragment(_: __ServiceFragment.Key) -> __ServiceFragment? {
                guard case .service(let value) = self else { return nil }
                return value.fragment(.service)
            }

            struct Person: Codable, Sendable, Hashable {
                fileprivate let id: ID
                fileprivate let name: String
                fileprivate let email: String

                var __typename: String { "Person" }
                func fragment(_: __PersonFragment.Key) -> __PersonFragment {
                    .init(id: id, name: name, email: email)
                }
                func fragment(_: EntityFields.Key) -> EntityFields { .init(id: id, name: name) }
            }

            struct Service: Codable, Sendable, Hashable {
                fileprivate let id: ID
                fileprivate let name: String
                fileprivate let purpose: String?
                fileprivate let owner: String?

                var __typename: String { "Service" }
                func fragment(_: EntityFields.Key) -> EntityFields { .init(id: id, name: name) }
                func fragment(_: __ServiceFragment.Key) -> __ServiceFragment {
                    .init(id: id, name: name, purpose: purpose, owner: owner)
                }
            }

            struct Other: Codable, Sendable, Hashable {
                let __typename: String
            }
        }
    }
}

struct Person: Codable, Sendable, Hashable {
    fileprivate let id: ID
    fileprivate let name: String
    let email: String

    func fragment(_: EntityFields.Key) -> EntityFields { .init(id: id, name: name) }

    enum Key { case person }
}

typealias __PersonFragment = Person

struct Service: Codable, Sendable, Hashable {
    fileprivate let id: ID
    fileprivate let name: String
    let purpose: String?
    let owner: String?

    func fragment(_: EntityFields.Key) -> EntityFields { .init(id: id, name: name) }

    enum Key { case service }
}

typealias __ServiceFragment = Service

struct EntityFields: Codable, Sendable, Hashable {
    let id: ID
    let name: String

    enum Key { case entityFields }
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
