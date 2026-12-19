import SwiftUI

// Initial UI by Gemma; reviewed and corrected for layout, Markdown and streaming.
@MainActor
struct ChatView: View {
    @ObservedObject var vm: ChatViewModel
    @State private var isSettingsPresented = false
    @State private var isHistoryPresented = false
    @FocusState private var composerFocused: Bool
    private let teal = Color(red: 0.13, green: 0.61, blue: 0.49)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if vm.messages.isEmpty { emptyState }
                else { transcript }
                if let error = vm.errorMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.circle")
                        Text(error).font(.footnote)
                        Spacer()
                        Button { vm.errorMessage = nil } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Dismiss error")
                    }.foregroundStyle(.red).padding(12)
                }
                composer
            }
            .background(Color(.systemBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { isHistoryPresented = true } label: { Image(systemName: "sidebar.left") }
                        .accessibilityLabel("Chat history")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 2) {
                        Text("Gemma Pocket").font(.headline)
                        Text(vm.model).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { vm.newChat() } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("New chat")
                    Button { isSettingsPresented = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $isSettingsPresented) { SettingsView(vm: vm) }
            .sheet(isPresented: $isHistoryPresented) { HistoryView(vm: vm) }
        }
    }

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "sparkles")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(teal)
                    .frame(width: 78, height: 78)
                    .background(teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 25))
                    .accessibilityHidden(true)
                VStack(spacing: 7) {
                    Text("How can I help?").font(.largeTitle.bold())
                    Text("Your private AI, wherever you are.").font(.subheadline).foregroundStyle(.secondary)
                }.multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    suggestion("Write some code", icon: "chevron.left.forwardslash.chevron.right")
                    suggestion("Help me solve a problem", icon: "lightbulb")
                    suggestion("Plan a new project", icon: "list.bullet.rectangle")
                }
                if vm.baseURL.isEmpty {
                    Button("Connect to LM Studio") { isSettingsPresented = true }.font(.subheadline.weight(.semibold))
                }
            }.padding(24).frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center)
    }

    private func suggestion(_ title: String, icon: String) -> some View {
        Button {
            vm.draft = title; composerFocused = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(teal).frame(width: 24)
                Text(title).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
            }.padding(15)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(vm.messages) { message in
                        MessageBubble(message: message).id(message.id)
                    }
                    if vm.isGenerating {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Gemma is responding…").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(16).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: vm.messages.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: vm.messages.last?.content.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 12) {
                TextField("Message Gemma…", text: $vm.draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($composerFocused)
                    .padding(.vertical, 10)
                    .accessibilityLabel("Message input")
                Button {
                    if vm.isGenerating { vm.stop() }
                    else { vm.send(); composerFocused = false }
                } label: {
                    Image(systemName: vm.isGenerating ? "stop.fill" : "arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(vm.isGenerating || !vm.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? teal : Color.gray, in: Circle())
                }.disabled(!vm.isGenerating && vm.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(vm.isGenerating ? "Stop generation" : "Send message")
            }.padding(10).padding(.leading, 6)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 26))
            Text("Private connection · Local AI").font(.caption2).foregroundStyle(.secondary)
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
    }
}

struct MessageBubble: View {
    let message: ChatMessage
    private var rendered: AttributedString {
        (try? AttributedString(markdown: message.content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.content)
    }
    var body: some View {
        if message.role == "user" {
            HStack {
                Spacer(minLength: 44)
                Text(message.content).textSelection(.enabled)
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label("Gemma", systemImage: "sparkles").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if !message.content.isEmpty {
                    Text(rendered).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    Button { UIPasteboard.general.string = message.content } label: {
                        Image(systemName: "doc.on.doc").font(.caption).foregroundStyle(.secondary)
                    }.accessibilityLabel("Copy response")
                }
            }
        }
    }
}
