import Foundation
import Observation

enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return String(localized: "System")
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        }
    }
}

/// Observable app settings. Non-sensitive preferences persist to
/// UserDefaults; provider API keys go to the Keychain via `SecretStore`.
@Observable
@MainActor
final class SettingsStore {
    private enum DefaultsKeys {
        static let theme = "settings.theme"
        static let providerID = "settings.provider"
        static let modelID = "settings.model"
        static let biometricLock = "settings.biometricLock"
        static let hidePreviews = "settings.hidePreviews"
        static let developerMode = "settings.developerMode"
        static let serverURL = "settings.serverURL"
    }

    static let defaultServerURL = "https://api.encryptr.example.com"

    private let defaults: UserDefaults
    private let secrets: any SecretStore

    var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: DefaultsKeys.theme) }
    }
    var selectedProviderID: String {
        didSet { defaults.set(selectedProviderID, forKey: DefaultsKeys.providerID) }
    }
    var selectedModelID: String {
        didSet { defaults.set(selectedModelID, forKey: DefaultsKeys.modelID) }
    }
    var biometricLockEnabled: Bool {
        didSet { defaults.set(biometricLockEnabled, forKey: DefaultsKeys.biometricLock) }
    }
    /// Replaces conversation previews in the list with a lock glyph.
    var hideConversationPreviews: Bool {
        didSet { defaults.set(hideConversationPreviews, forKey: DefaultsKeys.hidePreviews) }
    }
    var developerModeEnabled: Bool {
        didSet { defaults.set(developerModeEnabled, forKey: DefaultsKeys.developerMode) }
    }
    var serverURLString: String {
        didSet { defaults.set(serverURLString, forKey: DefaultsKeys.serverURL) }
    }

    init(defaults: UserDefaults = .standard, secrets: any SecretStore) {
        self.defaults = defaults
        self.secrets = secrets
        self.theme = AppTheme(rawValue: defaults.string(forKey: DefaultsKeys.theme) ?? "") ?? .system
        self.selectedProviderID = defaults.string(forKey: DefaultsKeys.providerID) ?? "mock"
        self.selectedModelID = defaults.string(forKey: DefaultsKeys.modelID) ?? "demo-1"
        self.biometricLockEnabled = defaults.bool(forKey: DefaultsKeys.biometricLock)
        self.hideConversationPreviews = defaults.bool(forKey: DefaultsKeys.hidePreviews)
        self.developerModeEnabled = defaults.bool(forKey: DefaultsKeys.developerMode)
        self.serverURLString = defaults.string(forKey: DefaultsKeys.serverURL) ?? Self.defaultServerURL
    }

    // MARK: - API keys (Keychain only)

    func apiKey(for providerID: String) -> String? {
        guard let data = try? secrets.data(for: ProviderSupport.apiKeyStorageKey(providerID: providerID)) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func setAPIKey(_ key: String, for providerID: String) {
        let storageKey = ProviderSupport.apiKeyStorageKey(providerID: providerID)
        if key.isEmpty {
            try? secrets.removeData(for: storageKey)
        } else {
            try? secrets.set(Data(key.utf8), for: storageKey)
        }
    }
}
