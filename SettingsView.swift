import SwiftUI

struct SettingsView: View {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var status = ""
    @State private var busy = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Private server") {
                    TextField("https://your-server.example/tunel", text: $vm.baseURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("LM Studio API token", text: $vm.token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("Use a protected Cloudflare Tunnel path or private HTTPS network. Never expose LM Studio directly.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Gateway key") {
                    SecureField("64-character gateway key", text: $vm.gatewayKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("Use the key generated on your PC for the existing host /tunel route.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Cloudflare Access (alternative)") {
                    TextField("Service token client ID", text: $vm.accessClientID).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Service token client secret", text: $vm.accessClientSecret).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("Only needed for an Access-protected tunnel when no gateway key is configured.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Model") {
                    TextField("Model identifier", text: $vm.model).textInputAutocapitalization(.never).autocorrectionDisabled()
                    ForEach(vm.availableModels, id: \.self) { model in
                        Button { vm.model = model } label: {
                            HStack { Text(model); Spacer(); if model == vm.model { Image(systemName: "checkmark") } }
                        }
                    }
                    Button(busy ? "Connecting…" : "Test connection & load models") {
                        busy = true; status = ""
                        Task {
                            defer { busy = false }
                            do { try await vm.fetchModels(); status = "Connected · \(vm.availableModels.count) models" }
                            catch { status = error.localizedDescription }
                        }
                    }.disabled(busy)
                    if !status.isEmpty { Text(status).font(.footnote) }
                }
                Section("Privacy") { Text("Chats stay on this iPhone and are sent to your configured server. The token is stored in Keychain. No analytics or MCP tools.") }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("Done") { do { try vm.saveSettings(); dismiss() } catch { status = error.localizedDescription } }
            } }
        }
    }
}
struct HistoryView: View {
    @ObservedObject var vm: ChatViewModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Button { vm.newChat(); dismiss() } label: { Label("New chat", systemImage: "square.and.pencil") }
                ForEach(vm.conversations) { conversation in
                    Button { vm.open(conversation); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(conversation.title).foregroundStyle(.primary)
                            Text(conversation.updated, style: .date).font(.caption).foregroundStyle(.secondary)
                        }
                    }.swipeActions { Button(role: .destructive) { vm.delete(conversation) } label: { Label("Delete", systemImage: "trash") } }
                }
            }.navigationTitle("Chats")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
