import Foundation
import SwiftData

/// Composition root. The only place concrete implementations meet — every
/// object below receives its collaborators here. No singletons anywhere:
/// this graph is built once in `EncryptrApp` and handed down.
@MainActor
final class AppDependencies {
    let settings: SettingsStore
    let conversationUseCases: ConversationUseCases
    let sendMessage: SendMessageUseCase
    let messages: any MessageRepository
    let conversations: any ConversationRepository
    let drafts: any DraftRepository
    let auth: any AuthRepository
    let providers: ProviderRegistry
    let remoteSync: RemoteSyncService
    let offlineQueue: OfflineQueueService
    let biometrics: BiometricLockService
    let clipboard: ClipboardGuard
    let jailbreak: JailbreakDetector
    let identity: IdentityKeyManager
    let masterKeys: MasterKeyProvider
    let persistence: PersistenceStore
    private let secretStore: any SecretStore

    init(inMemory: Bool = false, secrets: (any SecretStore)? = nil) throws {
        let secretStore: any SecretStore = secrets ?? KeychainStore()
        let engine = AESGCMEngine()

        // Crypto stack
        let masterKeys = MasterKeyProvider(secrets: secretStore, engine: engine)
        let conversationKeys = ConversationKeyStore(
            secrets: secretStore,
            engine: engine,
            masterKeyProvider: masterKeys
        )
        let identity = IdentityKeyManager(secrets: secretStore)

        // Persistence
        let container = try PersistenceStore.makeContainer(inMemory: inMemory)
        let store = PersistenceStore(modelContainer: container)

        // Repositories
        let conversations = SwiftDataConversationRepository(
            store: store, keys: conversationKeys, engine: engine
        )
        let messages = SwiftDataMessageRepository(
            store: store, keys: conversationKeys, engine: engine
        )
        let drafts = SwiftDataDraftRepository(
            store: store, keys: conversationKeys, engine: engine
        )

        // Settings (needed before providers for server URL / API keys)
        let settings = SettingsStore(secrets: secretStore)

        // Networking
        let providerSession = SessionFactory.makeProviderSession()
        let backendURL = URL(string: settings.serverURLString)
            ?? URL(string: SettingsStore.defaultServerURL)!
        // Pin hashes are placeholders until a production backend exists;
        // an empty pin set means "system trust" for that host.
        let pinnedSession = SessionFactory.makePinnedSession(pinnedHosts: [:])
        let refreshClient = APIClient(baseURL: backendURL, session: pinnedSession)
        let tokens = TokenStore(secrets: secretStore, refreshClient: refreshClient)
        let apiClient = APIClient(baseURL: backendURL, session: pinnedSession, tokens: tokens)

        // Providers. The Encryptr server provider streams through the backend
        // WebSocket (E2E-encrypted transport); the rest hit vendors directly.
        let registry = ProviderRegistry(providers: [
            MockProvider(),
            EncryptrServerProvider(baseURL: backendURL, session: pinnedSession, tokens: tokens),
            OpenAIProvider(session: providerSession, secrets: secretStore),
            AnthropicProvider(session: providerSession, secrets: secretStore),
            OllamaProvider(session: providerSession),
        ])
        let remoteSync = RemoteSyncService(api: apiClient)

        let connectivity = ConnectivityMonitor()
        let offlineQueue = OfflineQueueService(messages: messages)
        connectivity.onChange { isOnline in
            offlineQueue.connectivityChanged(isOnline: isOnline)
        }

        // Domain
        self.conversationUseCases = ConversationUseCases(
            conversations: conversations, messages: messages
        )
        self.sendMessage = SendMessageUseCase(
            messages: messages,
            conversations: conversations,
            providers: registry,
            connectivity: connectivity
        )

        self.settings = settings
        self.messages = messages
        self.conversations = conversations
        self.drafts = drafts
        self.auth = AuthService(
            api: apiClient, tokens: tokens, secrets: secretStore,
            identity: identity, remoteSync: remoteSync
        )
        self.providers = registry
        self.remoteSync = remoteSync
        self.offlineQueue = offlineQueue
        self.biometrics = BiometricLockService()
        self.clipboard = ClipboardGuard()
        self.jailbreak = JailbreakDetector()
        self.identity = identity
        self.masterKeys = masterKeys
        self.persistence = store
        self.secretStore = secretStore
    }

    /// Erases every trace of local data: database, conversation keys,
    /// identity, master key, auth tokens, and provider keys.
    func deleteAllLocalData() async throws {
        try await persistence.deleteEverything()
        try secretStore.removeAll()
    }

    /// In-memory graph for previews and UI tests.
    static func preview() -> AppDependencies {
        // In-memory secret store + database never touch the real Keychain.
        guard let dependencies = try? AppDependencies(inMemory: true, secrets: InMemorySecretStore()) else {
            preconditionFailure("Failed to create preview dependencies")
        }
        return dependencies
    }
}
