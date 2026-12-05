import XCTest
@testable import BlocksmithDomain

final class ModDomainTests: XCTestCase {
    func testContentFilenameValidatorSupportsJarZipAndDisabledToggles() throws {
        XCTAssertEqual(try ContentFilenameValidator.validate("sodium-fabric-0.6.0.jar"), "sodium-fabric-0.6.0.jar")
        XCTAssertEqual(try ContentFilenameValidator.validate("ComplementaryReimagined.zip"), "ComplementaryReimagined.zip")
        XCTAssertTrue(ContentFilenameValidator.isDisabledFilename("sodium.jar.disabled"))
        XCTAssertFalse(ContentFilenameValidator.isDisabledFilename("sodium.jar"))
        XCTAssertEqual(ContentFilenameValidator.baseFilename(from: "sodium.jar.disabled"), "sodium.jar")
        XCTAssertEqual(try ContentFilenameValidator.toggledFilename(from: "sodium.jar", enabled: false), "sodium.jar.disabled")
        XCTAssertEqual(try ContentFilenameValidator.toggledFilename(from: "sodium.jar.disabled", enabled: true), "sodium.jar")
    }

    func testContentFilenameValidatorRejectsTraversalAndEmptyNames() {
        let unsafeNames = ["", "   ", ".", "..", "../mod.jar", "sub/mod.jar", "sub\\mod.jar", "mod..jar", "bad\0name.jar"]
        for candidate in unsafeNames {
            XCTAssertThrowsError(try ContentFilenameValidator.validate(candidate)) { error in
                guard case ModError.invalidFilename = error else {
                    XCTFail("Expected invalidFilename for \(candidate), got \(error)")
                    return
                }
            }
        }
    }

    func testDependencyResolverOrdersDependenciesBeforeRootAndSkipsInstalledAndOptional() async throws {
        let root = ModProjectVersion(
            id: "v-root",
            provider: .modrinth,
            projectID: "proj-root",
            name: "Sodium Plus",
            versionNumber: "1.0.0",
            dependencies: [
                ModDependency(projectID: "proj-api", versionID: "v-api", dependencyType: .required),
                ModDependency(projectID: "proj-already", versionID: "v-already", dependencyType: .required),
                ModDependency(projectID: "proj-optional", versionID: "v-optional", dependencyType: .optional),
            ]
        )

        let api = ModProjectVersion(
            id: "v-api",
            provider: .modrinth,
            projectID: "proj-api",
            name: "Fabric API",
            versionNumber: "0.100.0",
            dependencies: [
                ModDependency(projectID: "proj-core", versionID: "v-core", dependencyType: .required),
            ]
        )

        let core = ModProjectVersion(
            id: "v-core",
            provider: .modrinth,
            projectID: "proj-core",
            name: "Shared Core",
            versionNumber: "2.0.0",
            dependencies: []
        )

        let versionsByProject = [
            "proj-api": api,
            "proj-core": core,
        ]

        let resolved = try await ModDependencyResolver.resolveRequiredGraph(
            rootVersion: root,
            installedProjectIDs: ["proj-already"]
        ) { projectID, _ in
            guard let match = versionsByProject[projectID] else {
                throw ModError.dependencyResolutionFailed(projectID: projectID, reason: "Missing")
            }
            return match
        }

        XCTAssertEqual(resolved.map(\.projectID), ["proj-core", "proj-api", "proj-root"])
    }

    func testDependencyResolverDeduplicatesDiamondDependencies() async throws {
        let root = ModProjectVersion(
            id: "v-root",
            provider: .modrinth,
            projectID: "root",
            name: "Root",
            versionNumber: "1.0",
            dependencies: [
                ModDependency(projectID: "left", dependencyType: .required),
                ModDependency(projectID: "right", dependencyType: .required),
            ]
        )
        let left = ModProjectVersion(
            id: "v-left",
            provider: .modrinth,
            projectID: "left",
            name: "Left",
            versionNumber: "1.0",
            dependencies: [ModDependency(projectID: "shared", dependencyType: .required)]
        )
        let right = ModProjectVersion(
            id: "v-right",
            provider: .modrinth,
            projectID: "right",
            name: "Right",
            versionNumber: "1.0",
            dependencies: [ModDependency(projectID: "shared", dependencyType: .required)]
        )
        let shared = ModProjectVersion(
            id: "v-shared",
            provider: .modrinth,
            projectID: "shared",
            name: "Shared",
            versionNumber: "1.0"
        )

        let catalog = ["left": left, "right": right, "shared": shared]
        let resolved = try await ModDependencyResolver.resolveRequiredGraph(rootVersion: root) { projectID, _ in
            catalog[projectID]!
        }

        XCTAssertEqual(resolved.map(\.projectID), ["shared", "left", "right", "root"])
    }

    func testDependencyResolverDetectsCycles() async {
        let root = ModProjectVersion(
            id: "v-a",
            provider: .modrinth,
            projectID: "mod-a",
            name: "Mod A",
            versionNumber: "1.0",
            dependencies: [ModDependency(projectID: "mod-b", dependencyType: .required)]
        )
        let modB = ModProjectVersion(
            id: "v-b",
            provider: .modrinth,
            projectID: "mod-b",
            name: "Mod B",
            versionNumber: "1.0",
            dependencies: [ModDependency(projectID: "mod-a", dependencyType: .required)]
        )

        do {
            _ = try await ModDependencyResolver.resolveRequiredGraph(rootVersion: root) { projectID, _ in
                if projectID == "mod-b" { return modB }
                return root
            }
            XCTFail("Expected cyclicDependency error")
        } catch let error as ModError {
            guard case .cyclicDependency(let chain) = error else {
                XCTFail("Unexpected ModError: \(error)")
                return
            }
            XCTAssertEqual(chain, ["mod-a", "mod-b", "mod-a"])
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
