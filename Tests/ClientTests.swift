import XCTest
@testable import GemmaPocket

final class ClientTests: XCTestCase {
    func testEndpoint() throws {
        XCTAssertEqual(try LMClient.endpoint("https://example.test/v1/", path: "models").absoluteString, "https://example.test/v1/models")
    }
    func testRejectsInsecureAndCredentials() {
        for url in ["http://example.test", "https://user:pass@example.test", "https://example.test/path", "https://example.test?secret=1"] {
            XCTAssertThrowsError(try LMClient.endpoint(url, path: "models"))
        }
    }
    func testSSE() throws {
        XCTAssertEqual(try LMClient.content(from: #"data: {"choices":[{"delta":{"content":"hello"}}]}"#), "hello")
        XCTAssertNil(try LMClient.content(from: "data: [DONE]"))
        XCTAssertNil(try LMClient.content(from: #"data: {"choices":[{"delta":{"reasoning_content":"private"}}]}"#))
        XCTAssertThrowsError(try LMClient.content(from: "data: invalid"))
    }
    @MainActor func testContextBudget() {
        let old = ChatMessage(role: "user", content: String(repeating: "x", count: 100))
        let latest = ChatMessage(role: "user", content: "hi")
        XCTAssertEqual(ChatViewModel.context([old, latest], budget: 40), [latest])
    }
}
