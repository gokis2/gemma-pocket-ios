import Foundation
import SwiftUI
import Security

enum TokenStore {
    private static func query(_ account: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "GemmaPocket", kSecAttrAccount as String: account] }
    static func load(_ account: String = "lmstudio-token") -> String {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ token: String, account: String = "lmstudio-token") throws {
        let query = Self.query(account)
        if token.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw ChatError.keychain }
            return
        }
        let data = Data(token.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw ChatError.keychain }
        } else if status != errSecSuccess { throw ChatError.keychain }
    }
}
@MainActor final class ChatViewModel: ObservableObject {
    @Published var draft = ""
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var conversations: [Conversation] = []
    @Published private(set) var isGenerating = false
    @Published var errorMessage: String?
    @Published var baseURL = UserDefaults.standard.string(forKey: "baseURL") ?? ""
    @Published var model = UserDefaults.standard.string(forKey: "model") ?? "gemma-4-12b-it-qat"
    @Published var token = TokenStore.load()
    @Published var accessClientID = TokenStore.load("cf-client-id")
    @Published var accessClientSecret = TokenStore.load("cf-client-secret")
    @Published var gatewayKey = TokenStore.load("gateway-key")
    @Published var availableModels: [String] = []
    private var currentID = UUID()
    private var generation: Task<Void, Never>?
    private var generationID = UUID()
    private var historyURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("GemmaPocket/history.json")
    }
    init() {
        if let url = historyURL, let data = try? Data(contentsOf: url),
           let history = try? JSONDecoder().decode([Conversation].self, from: data) {
            conversations = history
            if let first = history.first { currentID = first.id; messages = first.messages }
        }
    }
    func saveSettings() throws {
        _ = try LMClient.endpoint(baseURL, path: "models")
        try TokenStore.save(token)
        try TokenStore.save(accessClientID, account: "cf-client-id")
        try TokenStore.save(accessClientSecret, account: "cf-client-secret")
        try TokenStore.save(gatewayKey, account: "gateway-key")
        UserDefaults.standard.set(baseURL, forKey: "baseURL")
        UserDefaults.standard.set(model, forKey: "model")
    }
    func fetchModels() async throws {
        try saveSettings()
        availableModels = try await LMClient(baseURL: baseURL, token: token, accessClientID: accessClientID, accessClientSecret: accessClientSecret, gatewayKey: gatewayKey).models()
        if !availableModels.contains(model), let first = availableModels.first { model = first; try saveSettings() }
    }
    private func persist() {
        guard !messages.isEmpty else { return }
        conversations.removeAll { $0.id == currentID }
        conversations.insert(Conversation(id: currentID, messages: messages, updated: Date()), at: 0)
        writeHistory()
    }
    private func writeHistory() {
        guard let url = historyURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(conversations).write(to: url, options: [.atomic, .completeFileProtection])
        } catch { errorMessage = "Could not save chat history." }
    }
    func newChat() { stop(); currentID = UUID(); messages = []; draft = ""; errorMessage = nil }
    func open(_ conversation: Conversation) { stop(); currentID = conversation.id; messages = conversation.messages; draft = ""; errorMessage = nil }
    func delete(_ conversation: Conversation) {
        if currentID == conversation.id { newChat() }
        conversations.removeAll { $0.id == conversation.id }; writeHistory()
    }
    static func context(_ messages: [ChatMessage], budget: Int = 48000) -> [ChatMessage] {
        var selected: [ChatMessage] = []; var remaining = budget
        for message in messages.reversed() {
            let cost = message.content.utf8.count + 32
            if cost > remaining { break }
            selected.append(message); remaining -= cost
        }
        return Array(selected.reversed())
    }
    func send() {
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isGenerating, !prompt.isEmpty else { return }
        guard prompt.utf8.count <= 40000 else { errorMessage = "Message is too long."; return }
        do { try saveSettings(); guard !token.isEmpty else { throw ChatError.missingToken } }
        catch { errorMessage = error.localizedDescription; return }
        errorMessage = nil; draft = ""
        messages.append(ChatMessage(role: "user", content: prompt))
        persist()
        let input = Self.context(messages)
        let client = LMClient(baseURL: baseURL, token: token, accessClientID: accessClientID, accessClientSecret: accessClientSecret, gatewayKey: gatewayKey)
        let selectedModel = model
        let id = UUID(); generationID = id
        messages.append(ChatMessage(role: "assistant", content: ""))
        isGenerating = true
        generation = Task { [weak self] in
            guard let self else { return }
            do {
                try await client.stream(model: selectedModel, messages: input) { delta in
                    guard self.generationID == id, !self.messages.isEmpty else { return }
                    self.messages[self.messages.count - 1].content += delta
                }
                guard self.generationID == id else { return }
                if self.messages.last?.content.isEmpty == true { throw ChatError.emptyResponse }
            } catch {
                guard self.generationID == id else { return }
                if !(error is CancellationError) { self.errorMessage = error.localizedDescription }
            }
            guard self.generationID == id else { return }
            self.finish()
        }
    }
    private func finish() {
        if messages.last?.role == "assistant", messages.last?.content.isEmpty == true { messages.removeLast() }
        isGenerating = false; generation = nil; persist()
    }
    func stop() {
        guard isGenerating else { return }
        generationID = UUID(); generation?.cancel(); finish()
    }
}
