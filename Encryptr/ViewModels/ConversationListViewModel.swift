import Foundation
import Observation

@Observable
@MainActor
final class ConversationListViewModel {
    private let useCases: ConversationUseCases
    private let settings: SettingsStore

    private(set) var conversations: [Conversation] = []
    private(set) var archived: [Conversation] = []
    private(set) var isLoading = false
    var searchText = "" {
        didSet { searchTask?.cancel(); scheduleSearch() }
    }
    private(set) var searchResults: [Conversation]?
    var errorMessage: String?

    private var searchTask: Task<Void, Never>?

    init(useCases: ConversationUseCases, settings: SettingsStore) {
        self.useCases = useCases
        self.settings = settings
    }

    var pinned: [Conversation] { visible.filter(\.isPinned) }
    var recents: [Conversation] { visible.filter { !$0.isPinned } }

    private var visible: [Conversation] {
        searchResults ?? conversations
    }

    func load() async {
        isLoading = conversations.isEmpty
        defer { isLoading = false }
        do {
            conversations = try await useCases.list()
            archived = try await useCases.list(includeArchived: true).filter(\.isArchived)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createConversation() async -> Conversation? {
        do {
            let conversation = try await useCases.create(
                providerID: settings.selectedProviderID,
                modelID: settings.selectedModelID
            )
            await load()
            return conversation
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func rename(_ conversation: Conversation, to title: String) async {
        do {
            try await useCases.rename(id: conversation.id, title: title)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func togglePin(_ conversation: Conversation) async {
        do {
            try await useCases.togglePin(conversation)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setArchived(_ conversation: Conversation, archived: Bool) async {
        do {
            try await useCases.setArchived(id: conversation.id, archived: archived)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ conversation: Conversation) async {
        do {
            try await useCases.delete(id: conversation.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func scheduleSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = nil
            return
        }
        searchTask = Task {
            // Small debounce; decrypt-and-filter search is linear.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            searchResults = try? await useCases.search(query: query)
        }
    }
}
