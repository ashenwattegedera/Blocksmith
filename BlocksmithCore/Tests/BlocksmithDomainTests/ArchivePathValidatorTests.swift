import XCTest
@testable import BlocksmithDomain

final class ArchivePathValidatorTests: XCTestCase {
    func testAcceptsSafeRelativeArchivePaths() throws {
        let validPaths = [
            "blocksmith-instance.json",
            "minecraft/",
            "minecraft/options.txt",
            "minecraft/saves/My World/level.dat",
            "minecraft/mods/sodium-fabric-0.6.0.jar",
        ]
        XCTAssertNoThrow(try ArchivePathValidator.validateEntryPaths(validPaths))
    }

    func testRejectsPathTraversalAbsoluteBackslashNulAndDriveLetters() {
        let unsafeInputs = [
            "../evil.txt",
            "minecraft/../../etc/passwd",
            "/etc/passwd",
            "minecraft\\mods\\bad.jar",
            "C:Windows/win.ini",
            "minecraft/bad\0name.txt",
        ]

        for unsafePath in unsafeInputs {
            XCTAssertThrowsError(try ArchivePathValidator.validateEntryPaths([unsafePath])) { error in
                XCTAssertEqual(error as? InstanceError, .unsafeArchiveEntry(path: unsafePath))
            }
        }
    }

    func testRejectsSymlinkEntriesInZipInfoListing() {
        let safeListing = """
        -rw-r--r--  2.1 unx      412 bl defN 26-Nov-30 22:10 blocksmith-instance.json
        drwxr-xr-x  2.1 unx        0 bx stor 26-Nov-30 22:10 minecraft/
        -rw-r--r--  2.1 unx       24 bx defN 26-Nov-30 22:10 minecraft/options.txt
        """
        XCTAssertNoThrow(try ArchivePathValidator.validateZipInfoListing(safeListing))

        let maliciousListing = """
        -rw-r--r--  2.1 unx      412 bl defN 26-Nov-30 22:10 blocksmith-instance.json
        lrwxrwxrwx  3.0 unx       11 tx stor 26-Nov-30 22:10 minecraft/evil-link
        """
        XCTAssertThrowsError(try ArchivePathValidator.validateZipInfoListing(maliciousListing)) { error in
            guard case .unsafeArchiveEntry = error as? InstanceError else {
                XCTFail("Expected unsafeArchiveEntry")
                return
            }
        }
    }

    func testIsSafeRelativePathRejectsEscapesAndEmptyPaths() {
        XCTAssertTrue(ArchivePathValidator.isSafeRelativePath("org/ow2/asm/asm/9.6/asm-9.6.jar"))
        XCTAssertTrue(ArchivePathValidator.isSafeRelativePath("data/client.lzma"))

        for unsafePath in ["", "../lib.jar", "org/../../lib.jar", "/abs/lib.jar", "C:lib.jar", "org\\lib.jar", "org/\0.jar"] {
            XCTAssertFalse(ArchivePathValidator.isSafeRelativePath(unsafePath), unsafePath)
        }
    }

    func testIsSafePathComponentAllowsVersionIDsAndRejectsSeparators() {
        for safeName in ["1.21.4", "fabric-loader-0.16.9-1.21.4", "1.21.4-forge-54.0.20", "1.20 Pre-release 1"] {
            XCTAssertTrue(ArchivePathValidator.isSafePathComponent(safeName), safeName)
        }
        for unsafeName in ["", ".", "..", "../1.21.4", "a/b", "a\\b", "a\0b"] {
            XCTAssertFalse(ArchivePathValidator.isSafePathComponent(unsafeName), unsafeName)
        }
    }
}
