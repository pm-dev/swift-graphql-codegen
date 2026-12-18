// @generated
import GraphQL

struct SetFavoriteEpisodeMutation: GraphQLMutation {

    static let operationName: String? = "SetFavoriteEpisode"

    static let document = #"""
    mutation SetFavoriteEpisode($episode: Episode!) {
      setFavoriteEpisode(episode: $episode)
    }
    """#

    static let operationIdentifier = "877cc1821db5b5ac67aae53fca21c79b937ec92948a49a96a94f158c3611da3c"

    let variables: Variables

    let extensions: [String: AnyEncodable]?

    init(
        episode: Episode,
        extensions: [String: AnyEncodable]? = nil
    ) {
        self.variables = Variables(
            episode: episode
        )
        self.extensions = extensions
    }

    struct Variables: Encodable, Sendable {

        let episode: Episode
    }

    struct Data: Decodable, Sendable, Hashable {

        let setFavoriteEpisode: GraphQLEnum<Episode>
    }
}
