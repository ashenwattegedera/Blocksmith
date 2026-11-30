import XCTest
@testable import BlocksmithDomain

final class JavaRuntimeSelectionTests: XCTestCase {
    func testParsesModernAndLegacyJavaHomeOutputs() {
        let modernOutput = """
        Matching Java Virtual Machines (3):
            21.0.5 (arm64) "Eclipse Adoptium" - "OpenJDK 21.0.5" /Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home
            17.0.12 (x86_64) "Azul Systems, Inc." - "Zulu 17.52.17" /Library/Java/JavaVirtualMachines/zulu-17.jdk/Contents/Home
            1.8.0_432 (arm64) "Amazon" - "Corretto 8" /Library/Java/JavaVirtualMachines/corretto-8.jdk/Contents/Home
        """

        let parsed = JavaVersionParser.parseJavaHomeOutput(modernOutput)
        XCTAssertEqual(parsed.count, 3)

        XCTAssertEqual(parsed[0].versionString, "21.0.5")
        XCTAssertEqual(parsed[0].architecture, .arm64)
        XCTAssertEqual(parsed[0].vendor, "Eclipse Adoptium")
        XCTAssertEqual(parsed[0].homeURL.path, "/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home")

        XCTAssertEqual(parsed[1].versionString, "17.0.12")
        XCTAssertEqual(parsed[1].architecture, .x86_64)

        XCTAssertEqual(parsed[2].versionString, "1.8.0_432")
        XCTAssertEqual(parsed[2].architecture, .arm64)

        let legacyOutput = """
        Matching Java Virtual Machines (1):
            1.8.0_392, x86_64:\t"Java SE 8"\t/Library/Java/JavaVirtualMachines/jdk1.8.0_392.jdk/Contents/Home
        """
        let legacyParsed = JavaVersionParser.parseJavaHomeOutput(legacyOutput)
        XCTAssertEqual(legacyParsed.count, 1)
        XCTAssertEqual(legacyParsed[0].versionString, "1.8.0_392")
        XCTAssertEqual(legacyParsed[0].architecture, .x86_64)
        XCTAssertEqual(legacyParsed[0].vendor, "Java SE 8")

        let missingOutput = """
        The operation couldn’t be completed. Unable to locate a Java Runtime.
        Please visit http://www.java.com for information on installing Java.
        """
        XCTAssertTrue(JavaVersionParser.parseJavaHomeOutput(missingOutput).isEmpty)
        XCTAssertTrue(JavaVersionParser.parseJavaHomeOutput("").isEmpty)
    }

    func testParsesJavaVersionAndLipoOutputs() {
        let temurin21 = """
        openjdk version "21.0.5" 2024-10-15 LTS
        OpenJDK Runtime Environment Temurin-21.0.5+11 (build 21.0.5+11-LTS)
        OpenJDK 64-Bit Server VM Temurin-21.0.5+11 (build 21.0.5+11-LTS, mixed mode)
        """
        let parsed21 = JavaVersionParser.parseJavaVersionOutput(temurin21)
        XCTAssertEqual(parsed21?.versionString, "21.0.5")
        XCTAssertEqual(parsed21?.majorVersion, 21)
        XCTAssertEqual(parsed21?.vendor, "Eclipse Adoptium")

        let legacy8 = """
        java version "1.8.0_432"
        Java(TM) SE Runtime Environment (build 1.8.0_432-b06)
        Java HotSpot(TM) 64-Bit Server VM (build 25.432-b06, mixed mode)
        """
        let parsed8 = JavaVersionParser.parseJavaVersionOutput(legacy8)
        XCTAssertEqual(parsed8?.versionString, "1.8.0_432")
        XCTAssertEqual(parsed8?.majorVersion, 8)
        XCTAssertEqual(parsed8?.vendor, "Oracle")

        let ea23 = """
        openjdk version "23-ea" 2024-09-17
        OpenJDK Runtime Environment (aarch64)
        """
        let parsedEA = JavaVersionParser.parseJavaVersionOutput(ea23)
        XCTAssertEqual(parsedEA?.majorVersion, 23)
        XCTAssertEqual(parsedEA?.architectureHint, .arm64)

        XCTAssertEqual(JavaVersionParser.parseMajorVersion(from: "17.0.12"), 17)
        XCTAssertEqual(JavaVersionParser.parseMajorVersion(from: "1.8.0_432"), 8)
        XCTAssertEqual(JavaVersionParser.parseLipoArchsOutput("arm64\n"), .arm64)
        XCTAssertEqual(JavaVersionParser.parseLipoArchsOutput("x86_64\n"), .x86_64)
        XCTAssertEqual(JavaVersionParser.parseLipoArchsOutput("x86_64 arm64\n"), .universal)
        XCTAssertEqual(JavaVersionParser.parseLipoArchsOutput(""), .unknown)
    }

    func testSelectorPrioritizesExactMajorAndAppleSiliconAndNeverBlindlyPicksNewest() throws {
        let java8 = makeRuntime(path: "/jdk8/bin/java", version: "1.8.0_432", major: 8, arch: .arm64)
        let java17Intel = makeRuntime(path: "/jdk17-x64/bin/java", version: "17.0.12", major: 17, arch: .x86_64)
        let java17Arm = makeRuntime(path: "/jdk17-arm/bin/java", version: "17.0.10", major: 17, arch: .arm64)
        let java21Arm = makeRuntime(path: "/jdk21-arm/bin/java", version: "21.0.5", major: 21, arch: .arm64)
        let java22Arm = makeRuntime(path: "/jdk22-arm/bin/java", version: "22.0.2", major: 22, arch: .arm64)

        // Requires Java 17 -> selects ARM64 17 over x86_64 17 and over newer Java 21/22.
        let selected17 = try JavaRuntimeSelector.select(
            requiredMajorVersion: 17,
            discovered: [java22Arm, java21Arm, java17Intel, java17Arm, java8]
        )
        XCTAssertEqual(selected17.id, java17Arm.id)

        // Requires Java 8 -> never picks Java 17 or 21.
        let selected8 = try JavaRuntimeSelector.select(
            requiredMajorVersion: 8,
            discovered: [java21Arm, java17Arm, java8]
        )
        XCTAssertEqual(selected8.id, java8.id)

        // Requires Java 21 -> prefers exact 21 over 22, but falls back to 22 if 21 is missing.
        let selected21 = try JavaRuntimeSelector.select(
            requiredMajorVersion: 21,
            discovered: [java22Arm, java21Arm]
        )
        XCTAssertEqual(selected21.id, java21Arm.id)

        let selected21Fallback = try JavaRuntimeSelector.select(
            requiredMajorVersion: 21,
            discovered: [java22Arm, java17Arm]
        )
        XCTAssertEqual(selected21Fallback.id, java22Arm.id)

        // Rejects incompatible manual override instead of silently launching wrong Java.
        XCTAssertThrowsError(
            try JavaRuntimeSelector.select(
                requiredMajorVersion: 8,
                discovered: [java8],
                overrideRuntime: java21Arm
            )
        ) { error in
            XCTAssertEqual(
                error as? JavaRuntimeError,
                .incompatibleVersion(path: java21Arm.executableURL.path, foundMajor: 21, requiredMajor: 8)
            )
        }

        // Reports sorted discovered majors when none match.
        XCTAssertThrowsError(
            try JavaRuntimeSelector.select(
                requiredMajorVersion: 17,
                discovered: [java21Arm, java8]
            )
        ) { error in
            XCTAssertEqual(
                error as? JavaRuntimeError,
                .noCompatibleRuntimeFound(requiredMajor: 17, discoveredVersions: [8, 21])
            )
        }
    }

    private func makeRuntime(
        path: String,
        version: String,
        major: Int,
        arch: JavaArchitecture
    ) -> JavaRuntime {
        let executableURL = URL(fileURLWithPath: path)
        return JavaRuntime(
            executableURL: executableURL,
            homeURL: executableURL.deletingLastPathComponent().deletingLastPathComponent(),
            versionString: version,
            majorVersion: major,
            vendor: "TestVendor",
            architecture: arch
        )
    }
}
