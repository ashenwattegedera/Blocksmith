import XCTest
@testable import BlocksmithDomain

final class MavenCoordinateTests: XCTestCase {
    func testParsesStandardCoordinate() throws {
        let coord = try MavenCoordinate(rawValue: "com.mojang:brigadier:1.3.10")
        XCTAssertEqual(coord.group, "com.mojang")
        XCTAssertEqual(coord.artifact, "brigadier")
        XCTAssertEqual(coord.version, "1.3.10")
        XCTAssertNil(coord.classifier)
        XCTAssertEqual(coord.packaging, "jar")
        XCTAssertEqual(coord.deduplicationKey, "com.mojang:brigadier")
        XCTAssertEqual(coord.relativePath, "com/mojang/brigadier/1.3.10/brigadier-1.3.10.jar")
    }

    func testParsesClassifierAndPackaging() throws {
        let coord = try MavenCoordinate(rawValue: "org.lwjgl:lwjgl:3.3.3:natives-macos-arm64@zip")
        XCTAssertEqual(coord.classifier, "natives-macos-arm64")
        XCTAssertEqual(coord.packaging, "zip")
        XCTAssertEqual(coord.deduplicationKey, "org.lwjgl:lwjgl:natives-macos-arm64")
        XCTAssertEqual(
            coord.relativePath,
            "org/lwjgl/lwjgl/3.3.3/lwjgl-3.3.3-natives-macos-arm64.zip"
        )
    }

    func testRejectsMalformedAndUnsafeCoordinates() {
        let invalid = [
            "",
            "only:two",
            "a:b:c:d:e",
            "com.example::1.0",
            "com.example:../escape:1.0",
            "com.example:lib:1.0/bad",
            "com.example:lib:1.0@",
        ]

        for raw in invalid {
            XCTAssertThrowsError(try MavenCoordinate(rawValue: raw), "Expected error for \(raw)") { error in
                XCTAssertEqual(error as? MinecraftError, .invalidMavenCoordinate(raw))
            }
        }
    }
}
