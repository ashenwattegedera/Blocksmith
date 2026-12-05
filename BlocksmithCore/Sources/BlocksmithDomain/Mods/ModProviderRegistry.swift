import Foundation

/// Registry mapping `ModProviderType` values to configured `ModProviding` adapters.
public struct ModProviderRegistry: Sendable {
    private let providers: [ModProviderType: any ModProviding]

    public init(providers: [any ModProviding] = []) {
        var mapped: [ModProviderType: any ModProviding] = [:]
        for provider in providers {
            mapped[provider.providerType] = provider
        }
        self.providers = mapped
    }

    public var registeredProviders: [ModProviderType] {
        ModProviderType.allCases.filter { providers[$0] != nil }
    }

    public func provider(for type: ModProviderType) throws -> any ModProviding {
        guard let provider = providers[type] else {
            throw ModError.unsupportedProvider(type)
        }
        return provider
    }
}
