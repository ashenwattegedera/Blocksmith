import XCTest
@testable import Blocksmith
import BlocksmithDomain
import BlocksmithApplication

@MainActor
final class InstanceEditorViewModelTests: XCTestCase {
    func testBuildsUpdatedInstanceAndDetectsChanges() async {
        let original = MinecraftInstance(
            name: "Survival",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9"),
            minimumMemoryMB: 512,
            maximumMemoryMB: 4096,
            jvmArguments: ["-XX:+UseG1GC"],
            gameArguments: []
        )
        let coordinator = MockInstanceCoordinator(initial: [original])
        var didInvokeCallback = false
        let viewModel = InstanceEditorViewModel(
            instance: original,
            instanceCoordinator: coordinator,
            onSaved: { didInvokeCallback = true }
        )

        XCTAssertFalse(viewModel.hasUnsavedChanges)
        XCTAssertTrue(viewModel.memoryRangeIsValid)

        viewModel.name = "  Fabric Modded  "
        viewModel.javaPathString = " /Library/Java/temurin-21/bin/java "
        viewModel.applyMemoryPreset(minimumMB: 1024, maximumMB: 8192)
        viewModel.jvmArgumentsText = " -XX:+UseZGC \n\n -XX:+ZGenerational "
        viewModel.gameArgumentsText = "--width\n1280"

        XCTAssertTrue(viewModel.hasUnsavedChanges)
        let updated = viewModel.buildUpdatedInstance()
        XCTAssertEqual(updated.name, "Fabric Modded")
        XCTAssertEqual(updated.javaPath?.path, "/Library/Java/temurin-21/bin/java")
        XCTAssertEqual(updated.minimumMemoryMB, 1024)
        XCTAssertEqual(updated.maximumMemoryMB, 8192)
        XCTAssertEqual(updated.jvmArguments, ["-XX:+UseZGC", "-XX:+ZGenerational"])
        XCTAssertEqual(updated.gameArguments, ["--width", "1280"])

        let saved = await viewModel.save()
        XCTAssertTrue(saved)
        XCTAssertTrue(didInvokeCallback)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testVanillaLoaderClearsLoaderConfigurationAndResetRestores() {
        let original = MinecraftInstance(
            name: "Modded",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9")
        )
        let coordinator = MockInstanceCoordinator(initial: [original])
        let viewModel = InstanceEditorViewModel(instance: original, instanceCoordinator: coordinator)

        viewModel.loaderType = .vanilla
        XCTAssertNil(viewModel.buildUpdatedInstance().loader)

        viewModel.minimumMemoryMB = 8192
        viewModel.maximumMemoryMB = 2048
        XCTAssertFalse(viewModel.memoryRangeIsValid)

        viewModel.resetChanges()
        XCTAssertEqual(viewModel.loaderType, .fabric)
        XCTAssertTrue(viewModel.memoryRangeIsValid)
        XCTAssertFalse(viewModel.hasUnsavedChanges)
    }

    func testSaveFailureSurfacesValidationError() async {
        let original = MinecraftInstance(name: "Valid", gameVersion: "1.21.4")
        let coordinator = MockInstanceCoordinator(initial: [original])
        let viewModel = InstanceEditorViewModel(instance: original, instanceCoordinator: coordinator)

        viewModel.relativeGameDirectory = "../escape"
        let saved = await viewModel.save()
        XCTAssertFalse(saved)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testLoadAvailableLoaderVersionsAutoSelectsRecommendedAndTracksChanges() async {
        let original = MinecraftInstance(name: "Vanilla", gameVersion: "1.21.4")
        let coordinator = MockInstanceCoordinator(initial: [original])
        let loaderCoordinator = MockEditorModLoaderCoordinator(versions: [
            LoaderVersion(loaderType: .fabric, version: "0.16.10-beta.1", gameVersion: "1.21.4", isStable: false),
            LoaderVersion(loaderType: .fabric, version: "0.16.9", gameVersion: "1.21.4", isStable: true, isRecommended: true),
        ])

        let viewModel = InstanceEditorViewModel(
            instance: original,
            instanceCoordinator: coordinator,
            modLoaderCoordinator: loaderCoordinator
        )

        XCTAssertFalse(viewModel.hasLoaderOrVersionChanges)
        viewModel.loaderType = .fabric
        await viewModel.loadAvailableLoaderVersions()

        XCTAssertEqual(viewModel.availableLoaderVersions.count, 2)
        XCTAssertEqual(viewModel.loaderVersion, "0.16.9")
        XCTAssertTrue(viewModel.hasLoaderOrVersionChanges)
        XCTAssertTrue(viewModel.hasUnsavedChanges)

        viewModel.loaderType = .vanilla
        await viewModel.loadAvailableLoaderVersions()
        XCTAssertTrue(viewModel.availableLoaderVersions.isEmpty)
        XCTAssertFalse(viewModel.hasLoaderOrVersionChanges)
    }

    func testEditorTabDefaultsAndMetadata() {
        let original = MinecraftInstance(name: "Vanilla", gameVersion: "1.21.4")
        let viewModel = InstanceEditorViewModel(
            instance: original,
            instanceCoordinator: MockInstanceCoordinator(initial: [original])
        )

        XCTAssertEqual(viewModel.selectedTab, .general)
        XCTAssertEqual(InstanceEditorTab.allCases.count, 6)
        for tab in InstanceEditorTab.allCases {
            XCTAssertFalse(tab.title.isEmpty)
            XCTAssertFalse(tab.systemImage.isEmpty)
        }
    }
}

private struct MockEditorModLoaderCoordinator: ModLoaderCoordinating {
    let versions: [LoaderVersion]
    var supportedLoaders: [LoaderConfiguration.LoaderType] { [.vanilla, .fabric] }

    func availableVersions(
        for loaderType: LoaderConfiguration.LoaderType,
        minecraftVersion: String,
        forceRefresh: Bool
    ) async throws -> [LoaderVersion] {
        versions.filter { $0.loaderType == loaderType && $0.gameVersion == minecraftVersion }
    }
}
