import XCTest
@testable import Blocksmith
import BlocksmithDomain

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
}
