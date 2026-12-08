import XCTest
@testable import Blocksmith

@MainActor
final class AppStateTests: XCTestCase {
    func testDefaultSelectedSectionIsAllInstances() {
        let state = AppState()
        XCTAssertEqual(state.selectedSection, .libraryAll)
        XCTAssertTrue(SidebarSection.libraryAll.isLibraryCategory)
    }

    func testSidebarSectionCategories() {
        for section in SidebarSection.librarySections {
            XCTAssertTrue(section.isLibraryCategory)
        }
        for section in SidebarSection.workspaceSections {
            XCTAssertFalse(section.isLibraryCategory)
        }
        XCTAssertEqual(SidebarSection.workspaceSections, [.downloads, .console, .mods])
        XCTAssertFalse(SidebarSection.accounts.isLibraryCategory)
    }
}
