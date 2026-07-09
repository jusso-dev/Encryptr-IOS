import Foundation

/// A selectable model offered by a provider.
struct AIModel: Identifiable, Hashable, Sendable {
    var id: String
    var displayName: String
    var providerID: String
}

/// Identifies a chat provider implementation. New providers register with
/// `ProviderRegistry`; nothing above the service layer switches on this.
struct ProviderDescriptor: Identifiable, Hashable, Sendable {
    var id: String
    var displayName: String
    var defaultModels: [AIModel]
    var requiresAPIKey: Bool
}
