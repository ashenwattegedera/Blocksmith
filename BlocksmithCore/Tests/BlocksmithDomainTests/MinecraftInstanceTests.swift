import XCTest
@testable import BlocksmithDomain

final class MinecraftInstanceTests: XCTestCase {
    func testCodableRoundTrip() throws {
        let createdAt = Date(timeIntervalSince1970: 1_796_034_600)
        let lastPlayedAt = Date(timeIntervalSince1970: 1_796_040_000)
        let instance = MinecraftInstance(
            id: UUID(uuidString: "8F6A2E3C-9B44-4B1E-8C2A-1A9E7D5C4B01")!,
            name: "Fabric Survival",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .fabric, version: "0.16.9"),
            javaPath: URL(fileURLWithPath: "/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home/bin/java"),
            minimumMemoryMB: 1024,
            maximumMemoryMB: 6144,
            jvmArguments: ["-XX:+UseG1GC"],
            gameArguments: ["--width", "1280"],
            relativeGameDirectory: "minecraft",
            iconName: "cube.fill",
            createdAt: createdAt,
            lastPlayedAt: lastPlayedAt
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(instance)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(MinecraftInstance.self, from: data)

        XCTAssertEqual(decoded, instance)
        XCTAssertEqual(decoded.schemaVersion, MinecraftInstance.currentSchemaVersion)
        XCTAssertTrue(decoded.isModded)
    }

    func testIsModdedReflectsLoaderType() {
        let unconfigured = MinecraftInstance(name: "Vanilla", gameVersion: "1.21.4")
        XCTAssertFalse(unconfigured.isModded)

        let explicitVanilla = MinecraftInstance(
            name: "Explicit Vanilla",
            gameVersion: "1.21.4",
            loader: LoaderConfiguration(type: .vanilla, version: "1.21.4")
        )
        XCTAssertFalse(explicitVanilla.isModded)

        for loaderType in [LoaderConfiguration.LoaderType.fabric, .forge, .neoforge, .quilt] {
            let modded = MinecraftInstance(
                name: loaderType.displayName,
                gameVersion: "1.21.4",
                loader: LoaderConfiguration(type: loaderType, version: "1.0.0")
            )
            XCTAssertTrue(modded.isModded)
        }
    }

    func testValidationRejectsEmptyName() {
        let instance = MinecraftInstance(name: "   \n", gameVersion: "1.21.4")
        XCTAssertThrowsError(try instance.validate()) { error in
            XCTAssertEqual(error as? InstanceError, .emptyName)
        }
    }

    func testValidationRejectsEmptyGameVersion() {
        let instance = MinecraftInstance(name: "Survival", gameVersion: " ")
        XCTAssertThrowsError(try instance.validate()) { error in
            XCTAssertEqual(error as? InstanceError, .emptyGameVersion)
        }
    }

    func testValidationRejectsInvalidMemoryRanges() {
        let tooLow = MinecraftInstance(
            name: "Low",
            gameVersion: "1.21.4",
            minimumMemoryMB: 64,
            maximumMemoryMB: 2048
        )
        XCTAssertThrowsError(try tooLow.validate()) { error in
            XCTAssertEqual(error as? InstanceError, .invalidMemoryRange(minimumMB: 64, maximumMB: 2048))
        }

        let minExceedsMax = MinecraftInstance(
            name: "Inverted",
            gameVersion: "1.21.4",
            minimumMemoryMB: 4096,
            maximumMemoryMB: 2048
        )
        XCTAssertThrowsError(try minExceedsMax.validate()) { error in
            XCTAssertEqual(error as? InstanceError, .invalidMemoryRange(minimumMB: 4096, maximumMB: 2048))
        }
    }

    func testValidationRejectsUnsafeRelativeGameDirectories() {
        let unsafePaths = [
            "",
            "   ",
            "/tmp/minecraft",
            "~/minecraft",
            "../outside",
            "minecraft/../../escape",
            "./minecraft",
            "minecraft//saves",
        ]

        for path in unsafePaths {
            let instance = MinecraftInstance(
                name: "Test",
                gameVersion: "1.21.4",
                relativeGameDirectory: path
            )
            XCTAssertThrowsError(try instance.validate(), "Expected rejection for path: \(path)") { error in
                XCTAssertEqual(error as? InstanceError, .invalidRelativeGameDirectory(path))
            }
        }
    }

    func testValidationRejectsUnsupportedSchemaVersion() {
        let future = MinecraftInstance(
            schemaVersion: 99,
            name: "Future",
            gameVersion: "1.21.4"
        )
        XCTAssertThrowsError(try future.validate()) { error in
            XCTAssertEqual(
                error as? StorageError,
                .unsupportedSchemaVersion(found: 99, supported: MinecraftInstance.currentSchemaVersion)
            )
        }
    }
}
