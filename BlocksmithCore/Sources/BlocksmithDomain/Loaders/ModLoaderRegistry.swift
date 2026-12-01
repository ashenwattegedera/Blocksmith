import Foundation

/// Registry mapping `LoaderConfiguration.LoaderType` values to concrete `ModLoaderInstalling` adapters.
public struct ModLoaderRegistry: Sendable {
    private let adapters: [LoaderConfiguration.LoaderType: any ModLoaderInstalling]

    public init(installers: [any ModLoaderInstalling] = []) {
        var mapped: [LoaderConfiguration.LoaderType: any ModLoaderInstalling] = [:]
        for installer in installers {
            mapped[installer.loaderType] = installer
        }
        self.adapters = mapped
    }

    /// All loader families registered in deterministic display order.
    public var supportedLoaders: [LoaderConfiguration.LoaderType] {
        LoaderConfiguration.LoaderType.allCases.filter { adapters[$0] != nil }
    }

    /// Returns the registered installer for `loaderType`, or throws `LoaderError.unsupportedLoader`.
    public func installer(for loaderType: LoaderConfiguration.LoaderType) throws -> any ModLoaderInstalling {
        guard let installer = adapters[loaderType] else {
            throw LoaderError.unsupportedLoader(loaderType)
        }
        return installer
    }
}
