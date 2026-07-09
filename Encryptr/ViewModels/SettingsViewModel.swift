import Foundation
import Observation

@Observable
@MainActor
final class SettingsViewModel {
    private let auth: any AuthRepository
    private let dependencies: AppDependencies

    let settings: SettingsStore
    let providers: ProviderRegistry
    let biometrics: BiometricLockService
    let jailbreak: JailbreakDetector

    private(set) var account: UserAccount?
    private(set) var identityKeys: IdentityPublicKeys?
    var errorMessage: String?

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.auth = dependencies.auth
        self.settings = dependencies.settings
        self.providers = dependencies.providers
        self.biometrics = dependencies.biometrics
        self.jailbreak = dependencies.jailbreak
    }

    var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    var modelsForSelectedProvider: [AIModel] {
        providers.descriptor(id: settings.selectedProviderID)?.defaultModels ?? []
    }

    func load() async {
        account = await auth.currentAccount()
        identityKeys = try? dependencies.identity.publicKeys()
    }

    func selectProvider(_ providerID: String) {
        settings.selectedProviderID = providerID
        if let first = providers.descriptor(id: providerID)?.defaultModels.first {
            settings.selectedModelID = first.id
        }
    }

    func signInAnonymously() async {
        do {
            account = try await auth.signInAnonymously()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signOut() async {
        do {
            try await auth.signOut()
            account = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteAccount() async {
        do {
            try await auth.deleteAccount()
            try await dependencies.deleteAllLocalData()
            account = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteLocalData() async {
        do {
            try await dependencies.deleteAllLocalData()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Public keys only — private keys are not exportable by design.
    var exportablePublicKeys: String {
        guard let keys = identityKeys else { return "" }
        return """
        Encryptr Public Identity
        Signing (Ed25519): \(keys.signingPublicKey.base64EncodedString())
        Key Agreement (X25519): \(keys.agreementPublicKey.base64EncodedString())
        """
    }
}
