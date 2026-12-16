import Foundation
import Testing
@testable import PluginFixtures

struct FragmentNameTests {
    @Test
    func decodesBothSpreadsAndTheConflictingAlias() throws {
        let response = Data(#"{"first":"Query","second":"Query","__typenameFragment":"Query"}"#.utf8)
        let result = try JSONDecoder().decode(FragmentNamesQuery.Data.self, from: response)

        #expect(result.__typenameFragment == "Query")
        #expect(result.___typenameFragment.first == "Query")
        #expect(result.____typenameFragment.second == "Query")
    }
}
