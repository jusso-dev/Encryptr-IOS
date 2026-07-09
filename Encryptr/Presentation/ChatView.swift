import SwiftUI

struct ChatView: View {
    let dependencies: AppDependencies

    @State private var viewModel: ChatViewModel
    @State private var editTarget: Message?
    @State private var editText = ""

    init(dependencies: AppDependencies, conversation: Conversation) {
        self.dependencies = dependencies
        _viewModel = State(
            initialValue: ChatViewModel(
                conversation: conversation,
                sendUseCase: dependencies.sendMessage,
                messageRepository: dependencies.messages,
                drafts: dependencies.drafts
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            transcript
            ComposerView(viewModel: viewModel, providers: dependencies.providers, settings: dependencies.settings)
        }
        .navigationTitle(viewModel.conversation.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .onDisappear {
            Task { await viewModel.persistDraft() }
        }
        .alert("Edit Message", isPresented: Binding(
            get: { editTarget != nil },
            set: { if !$0 { editTarget = nil } }
        )) {
            TextField("Message", text: $editText)
            Button("Resend") {
                if let target = editTarget {
                    viewModel.edit(target, newText: editText)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Something Went Wrong",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
            if !viewModel.messages.isEmpty {
                Button("Retry") { viewModel.regenerate() }
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(viewModel.messages) { message in
                        MessageBubbleView(
                            message: message,
                            onCopy: { dependencies.clipboard.copy(message.content) },
                            onDelete: { Task { await viewModel.delete(message) } },
                            onRegenerate: message.role == .assistant ? { viewModel.regenerate() } : nil,
                            onEdit: message.role == .user ? {
                                editText = message.content
                                editTarget = message
                            } : nil
                        )
                        .id(message.id)
                    }

                    if viewModel.phase == .thinking {
                        ThinkingIndicatorView()
                            .id("thinking")
                    }

                    if viewModel.phase == .streaming {
                        MessageBubbleView(
                            message: Message(
                                conversationID: viewModel.conversation.id,
                                role: .assistant,
                                content: viewModel.streamingText,
                                status: .streaming
                            ),
                            isStreaming: true,
                            onCopy: {}, onDelete: {}
                        )
                        .id("streaming")
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.streamingText) {
                withAnimation(.easeOut(duration: 0.1)) {
                    proxy.scrollTo("streaming", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.messages.count) {
                if let last = viewModel.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: viewModel.phase) {
                if viewModel.phase == .thinking {
                    proxy.scrollTo("thinking", anchor: .bottom)
                }
            }
            .overlay {
                if viewModel.messages.isEmpty && viewModel.phase == .idle {
                    ContentUnavailableView {
                        Label("Private Chat", systemImage: "lock.fill")
                    } description: {
                        Text("Messages are encrypted before they leave this device.")
                    }
                }
            }
        }
    }
}

/// Animated "thinking" dots shown before the first token arrives.
struct ThinkingIndicatorView: View {
    @State private var animating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(.secondary)
                    .frame(width: 8, height: 8)
                    .opacity(animating ? 1 : 0.3)
                    .animation(
                        reduceMotion ? nil :
                            .easeInOut(duration: 0.6)
                            .repeatForever()
                            .delay(Double(index) * 0.2),
                        value: animating
                    )
            }
        }
        .padding(14)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { animating = true }
        .accessibilityLabel("Assistant is thinking")
    }
}
