import SwiftUI

struct ConversationListView: View {
    let dependencies: AppDependencies

    @State private var viewModel: ConversationListViewModel
    @State private var path = NavigationPath()
    @State private var renameTarget: Conversation?
    @State private var renameText = ""
    @State private var showSettings = false
    @State private var showArchived = false

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        _viewModel = State(
            initialValue: ConversationListViewModel(
                useCases: dependencies.conversationUseCases,
                settings: dependencies.settings
            )
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Encryptr")
                .navigationDestination(for: Conversation.self) { conversation in
                    ChatView(dependencies: dependencies, conversation: conversation)
                }
                .searchable(text: $viewModel.searchText, prompt: "Search conversations")
                .toolbar { toolbarContent }
                .sheet(isPresented: $showSettings) {
                    SettingsView(dependencies: dependencies)
                }
                .sheet(isPresented: $showArchived) {
                    archivedSheet
                }
                .alert(
                    "Rename Conversation",
                    isPresented: Binding(
                        get: { renameTarget != nil },
                        set: { if !$0 { renameTarget = nil } }
                    )
                ) {
                    TextField("Title", text: $renameText)
                    Button("Rename") {
                        if let target = renameTarget {
                            Task { await viewModel.rename(target, to: renameText) }
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .task { await viewModel.load() }
                .refreshable { await viewModel.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.pinned.isEmpty && viewModel.recents.isEmpty {
            emptyState
        } else {
            conversationList
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Conversations", systemImage: "lock.shield")
        } description: {
            Text("Start a private, end-to-end encrypted chat.\nNot even the server can read it.")
        } actions: {
            Button {
                startNewConversation()
            } label: {
                Label("New Chat", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var conversationList: some View {
        List {
            if !viewModel.pinned.isEmpty {
                Section("Pinned") {
                    ForEach(viewModel.pinned) { conversation in
                        row(conversation)
                    }
                }
            }
            Section(viewModel.pinned.isEmpty ? "" : "Recent") {
                ForEach(viewModel.recents) { conversation in
                    row(conversation)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func row(_ conversation: Conversation) -> some View {
        NavigationLink(value: conversation) {
            ConversationRow(
                conversation: conversation,
                hidePreview: dependencies.settings.hideConversationPreviews
            )
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                Task { await viewModel.delete(conversation) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                Task { await viewModel.setArchived(conversation, archived: true) }
            } label: {
                Label("Archive", systemImage: "archivebox")
            }
            .tint(.orange)
        }
        .swipeActions(edge: .leading) {
            Button {
                Task { await viewModel.togglePin(conversation) }
            } label: {
                Label(
                    conversation.isPinned ? "Unpin" : "Pin",
                    systemImage: conversation.isPinned ? "pin.slash" : "pin"
                )
            }
            .tint(.indigo)
        }
        .contextMenu {
            Button {
                renameText = conversation.title
                renameTarget = conversation
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                Task { await viewModel.togglePin(conversation) }
            } label: {
                Label(
                    conversation.isPinned ? "Unpin" : "Pin",
                    systemImage: conversation.isPinned ? "pin.slash" : "pin"
                )
            }
            Button {
                Task { await viewModel.setArchived(conversation, archived: true) }
            } label: {
                Label("Archive", systemImage: "archivebox")
            }
            Divider()
            Button(role: .destructive) {
                Task { await viewModel.delete(conversation) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Settings")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                showArchived = true
            } label: {
                Image(systemName: "archivebox")
            }
            .accessibilityLabel("Archived chats")
            Button {
                startNewConversation()
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .accessibilityLabel("New chat")
            .keyboardShortcut("n", modifiers: .command)
        }
    }

    private var archivedSheet: some View {
        NavigationStack {
            List {
                ForEach(viewModel.archived) { conversation in
                    HStack {
                        Text(conversation.title)
                            .lineLimit(1)
                        Spacer()
                        Button("Unarchive") {
                            Task { await viewModel.setArchived(conversation, archived: false) }
                        }
                        .font(.callout)
                    }
                }
            }
            .overlay {
                if viewModel.archived.isEmpty {
                    ContentUnavailableView(
                        "No Archived Chats",
                        systemImage: "archivebox",
                        description: Text("Swipe a conversation to archive it.")
                    )
                }
            }
            .navigationTitle("Archived")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func startNewConversation() {
        Task {
            if let conversation = await viewModel.createConversation() {
                path.append(conversation)
            }
        }
    }
}

private struct ConversationRow: View {
    let conversation: Conversation
    let hidePreview: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: conversation.isPinned ? "pin.circle.fill" : "lock.circle.fill")
                .font(.title2)
                .foregroundStyle(conversation.isPinned ? Color.indigo : Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(hidePreview ? String(localized: "Encrypted conversation") : conversation.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(conversation.updatedAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

#Preview {
    ConversationListView(dependencies: .preview())
}
