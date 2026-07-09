import Foundation

/// Injected lookup table of AI providers. Built once at composition root;
/// immutable afterwards, so it is trivially Sendable.
struct ProviderRegistry: Sendable {
    private let providersByID: [String: any AIProvider]

    init(providers: [any AIProvider]) {
        self.providersByID = Dictionary(
            uniqueKeysWithValues: providers.map { ($0.descriptor.id, $0) }
        )
    }

    var all: [ProviderDescriptor] {
        providersByID.values.map(\.descriptor).sorted { $0.displayName < $1.displayName }
    }

    func provider(id: String) throws -> any AIProvider {
        guard let provider = providersByID[id] else {
            throw ProviderError.unknownProvider(id)
        }
        return provider
    }

    func descriptor(id: String) -> ProviderDescriptor? {
        providersByID[id]?.descriptor
    }
}
