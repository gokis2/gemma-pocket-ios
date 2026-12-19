import Foundation

struct LMClient {
    let baseURL: String
    let token: String
    var accessClientID: String = ""
    var accessClientSecret: String = ""
    var gatewayKey: String = ""
    static func endpoint(_ base: String, path: String) throws -> URL {
        guard var c = URLComponents(string: base.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              ["", "/", "/v1", "/v1/", "/tunel", "/tunel/", "/tunel/v1", "/tunel/v1/"].contains(c.percentEncodedPath) else {
            throw ChatError.invalidURL
        }
        c.path = (c.path.hasPrefix("/tunel") ? "/tunel/v1/" : "/v1/") + path
        guard let url = c.url else { throw ChatError.invalidURL }
        return url
    }
    func request(_ path: String) throws -> URLRequest {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ChatError.missingToken }
        var r = URLRequest(url: try Self.endpoint(baseURL, path: path))
        r.timeoutInterval = 180
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let requiresAccess = r.url?.path.hasPrefix("/tunel/") == true
        if requiresAccess && !gatewayKey.isEmpty {
            guard gatewayKey.count == 64, gatewayKey.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw ChatError.missingGateway }
            r.setValue(gatewayKey, forHTTPHeaderField: "X-Gemma-Gateway-Key")
        } else if requiresAccess {
            guard !accessClientID.isEmpty, !accessClientSecret.isEmpty,
                  !accessClientID.contains(where: { $0.isWhitespace }), !accessClientSecret.contains(where: { $0.isWhitespace }) else { throw ChatError.missingAccess }
            r.setValue(accessClientID, forHTTPHeaderField: "CF-Access-Client-Id")
            r.setValue(accessClientSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
        }
        return r
    }
    private struct ModelList: Decodable {
        struct Model: Decodable { let id: String }
        let data: [Model]
    }
    private struct Body: Encodable {
        struct Message: Encodable { let role: String; let content: String }
        let model: String
        let messages: [Message]
        let stream = true
        let max_tokens = 2048
    }
    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta
        }
        let choices: [Choice]
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }
    private func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw ChatError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw ChatError.status(http.statusCode) }
    }
    func models() async throws -> [String] {
        let s = session()
        defer { s.invalidateAndCancel() }
        let (data, response) = try await s.data(for: request("models"))
        try check(response)
        return try JSONDecoder().decode(ModelList.self, from: data).data.map(\.id).sorted()
    }
    static func content(from line: String) throws -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]" else { return nil }
        return try JSONDecoder().decode(Chunk.self, from: Data(payload.utf8)).choices.first?.delta.content
    }
    func stream(model: String, messages: [ChatMessage], onDelta: @MainActor (String) -> Void) async throws {
        var r = try request("chat/completions")
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        r.httpBody = try JSONEncoder().encode(Body(model: model, messages: messages.map { .init(role: $0.role, content: $0.content) }))
        let s = session()
        defer { s.invalidateAndCancel() }
        let (bytes, response) = try await s.bytes(for: r)
        try check(response)
        var done = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if line.hasPrefix("data:"), line.dropFirst(5).trimmingCharacters(in: .whitespaces) == "[DONE]" { done = true; break }
            if let delta = try Self.content(from: line), !delta.isEmpty { await onDelta(delta) }
        }
        if !done { throw ChatError.badResponse }
    }
}
