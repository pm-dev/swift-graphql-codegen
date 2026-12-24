import Foundation
import Testing
@testable import Fixtures

struct GraphQLResponseTests {
    private struct Payload: Decodable, Sendable {
        let name: String
    }

    @Test(arguments: [
        #"{"data":{"name":"Leia"}}"#,
        #"{"data":{"name":"Leia"},"errors":null}"#,
        #"{"data":{"name":"Leia"},"errors":[]}"#,
    ])
    func acceptsDataWithoutErrors(json: String) throws {
        let response = try JSONDecoder().decode(GraphQLResponse<Payload>.self, from: Data(json.utf8))
        guard case .executionResult(let result) = response, case .success(let data) = result.outcome else {
            Issue.record("Expected a successful execution")
            return
        }
        #expect(data.name == "Leia")
        #expect(result.data?.name == "Leia")
        #expect(result.errors == nil)
    }

    @Test
    func preservesPartialDataErrorsAndExtensions() throws {
        let json = Data("""
        {"data":{"name":"Leia"},"errors":[{"message":"Avatar unavailable"}],"extensions":{"trace":"abc"}}
        """.utf8)
        let response = try JSONDecoder().decode(GraphQLResponse<Payload>.self, from: json)
        guard case .executionResult(let result) = response,
              case .partial(let data, let errors) = result.outcome,
              case .string(let trace) = result.extensions?["trace"] else {
            Issue.record("Expected a partial result with a trace")
            return
        }
        #expect(data.name == "Leia")
        #expect(errors.first?.message == "Avatar unavailable")
        #expect(result.data?.name == data.name)
        #expect(result.errors?.first?.message == errors.first?.message)
        #expect(trace == "abc")
    }

    @Test
    func treatsExplicitNullDataAsAnExecutionResult() throws {
        let response = try JSONDecoder().decode(
            GraphQLResponse<Payload>.self,
            from: Data(
                #"""
                {
                  "data": null,
                  "errors": [{ "message": "The root result could not be resolved." }]
                }
                """#.utf8,
            ),
        )

        guard case .executionResult(let executionResult) = response,
              case .failure(let errors) = executionResult.outcome else {
            Issue.record("Expected an execution failure")
            return
        }
        #expect(errors.first?.message == "The root result could not be resolved.")
        #expect(executionResult.data == nil)
        #expect(executionResult.errors?.count == 1)
    }

    @Test
    func treatsAbsentDataAsARequestErrorResult() throws {
        let response = try JSONDecoder().decode(
            GraphQLResponse<Payload>.self,
            from: Data(
                #"""
                { "errors": [{ "message": "The request is invalid." }] }
                """#.utf8,
            ),
        )

        guard case .requestError(let requestError) = response else {
            Issue.record("Expected a request error result")
            return
        }
        #expect(requestError.errors.count == 1)
    }

    @Test(arguments: [
        #"{"data":null}"#,
        #"{"data":null,"errors":null}"#,
        #"{"data":null,"errors":[]}"#,
        #"{}"#,
        #"{"errors":null}"#,
        #"{"errors":[]}"#,
    ])
    func rejectsInvalidExecutionResults(json: String) {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(GraphQLResponse<Payload>.self, from: Data(json.utf8))
        }
    }

    @Test
    func rejectsNegativeErrorPathListIndices() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(
                GraphQLError.self,
                from: Data(
                    #"""
                    { "message": "Invalid path", "path": ["items", -1] }
                    """#.utf8,
                ),
            )
        }
    }
}
