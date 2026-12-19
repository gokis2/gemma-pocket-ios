import Foundation

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    let role: String
    var content: String
}
struct Conversation: Identifiable, Codable {
    var id = UUID()
    var messages: [ChatMessage] = []
    var updated = Date()
    var title: String { String(messages.first(where: { $0.role == "user" })?.content.prefix(55) ?? "New chat") }
}
enum ChatError: LocalizedError {
    case invalidURL, missingToken, missingAccess, missingGateway, badResponse, status(Int), emptyResponse, keychain
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Enter a valid HTTPS server URL, optionally ending in /tunel."
        case .missingGateway: return "Enter a valid 64-character gateway key."
        case .missingAccess: return "Enter the gateway key or both Cloudflare Access service token fields in Settings."
        case .missingToken: return "Add your LM Studio API token in Settings."
        case .badResponse: return "The server returned an unexpected response."
        case .status(let code): return "Server returned HTTP \(code). Check the server, model and token."
        case .emptyResponse: return "The model returned no visible answer."
        case .keychain: return "Could not save the API token securely."
        }
    }
}
