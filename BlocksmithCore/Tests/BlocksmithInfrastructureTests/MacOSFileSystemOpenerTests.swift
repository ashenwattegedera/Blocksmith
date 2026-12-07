import XCTest
@testable import BlocksmithInfrastructure
@testable import BlocksmithDomain

final class MacOSFileSystemOpenerTests: XCTestCase {
    private var tempRootURL: URL!

    override func setUp() {
        super.setUp()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("BlocksmithFileOpenerTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        super.tearDown()
    }

    func testOpenDirectoryRejectsNonFileURL() {
        let opener = MacOSFileSystemOpener()
        let webURL = URL(string: "https://example.com/mods")!

        XCTAssertThrowsError(try opener.openDirectory(at: webURL)) { error in
            guard case StorageError.ioFailure(let path, _) = error else {
                XCTFail("Expected StorageError.ioFailure, got \(error)")
                return
            }
            XCTAssertEqual(path, webURL.absoluteString)
        }
    }

    func testOpenFileRejectsMissingFile() {
        let opener = MacOSFileSystemOpener()
        let missingURL = tempRootURL.appendingPathComponent("missing-crash-report.txt", isDirectory: false)

        XCTAssertThrowsError(try opener.openFile(at: missingURL)) { error in
            guard case StorageError.ioFailure(let path, _) = error else {
                XCTFail("Expected StorageError.ioFailure, got \(error)")
                return
            }
            XCTAssertEqual(path, missingURL.standardizedFileURL.path)
        }
    }
}
