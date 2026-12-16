import Foundation
import Testing
@testable import PluginFixtures

struct GraphQLCodegenPluginTests {
    @Test
    func buildToolPluginGeneratesCompilableSources() {
        #expect(String(describing: PluginFixture().operationType) == "ValueQuery")
    }

    @Test
    func decodesDeprecatedFieldAlongsideFragment() throws {
        let json = #"{"container":"legacy","value":"DEADBEEF-0000-4000-8000-000000000000"}"#
        let response = try JSONDecoder().decode(ValueQuery.Data.self, from: Data(json.utf8))
        @diagnose(DeprecatedDeclaration, as: ignored)
        let oldValue = response.container

        #expect(oldValue == "legacy")
    }
}
