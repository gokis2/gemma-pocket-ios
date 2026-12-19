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
    func testTunnelEndpointAndHeaders() throws {
        XCTAssertEqual(try LMClient.endpoint("https://example.test/tunel/", path: "models").absoluteString, "https://example.test/tunel/v1/models")
        XCTAssertEqual(try LMClient.endpoint("https://example.test/tunel/v1", path: "chat/completions").absoluteString, "https://example.test/tunel/v1/chat/completions")
        let client = LMClient(baseURL: "https://example.test/tunel", token: "test", accessClientID: "id", accessClientSecret: "secret")
        let request = try client.request("models")
        XCTAssertEqual(request.value(forHTTPHeaderField: "CF-Access-Client-Id"), "id")
        XCTAssertEqual(request.value(forHTTPHeaderField: "CF-Access-Client-Secret"), "secret")
        XCTAssertThrowsError(try LMClient(baseURL: "https://example.test/tunel", token: "test").request("models"))
        XCTAssertThrowsError(try LMClient.endpoint("https://example.test/tunel/../v1", path: "models"))
    }
    func testGatewayKey() throws {
        let key = String(repeating: "a", count: 64)
        let client = LMClient(baseURL: "https://example.test/tunel", token: "test", gatewayKey: key)
        let request = try client.request("models")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Gemma-Gateway-Key"), key)
        XCTAssertNil(request.value(forHTTPHeaderField: "CF-Access-Client-Secret"))
        XCTAssertThrowsError(try LMClient(baseURL: "https://example.test/tunel", token: "test", gatewayKey: "bad").request("models"))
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
