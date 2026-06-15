import XCTest
@testable import StorageManager

final class DeleteServiceTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/test")

    private func makeService(_ fs: FakeFileSystem) -> DeleteService {
        DeleteService(fileSystem: fs, pathGuard: PathGuard(home: home))
    }

    func testTrashesViaTrashNotPermanentDelete() {
        let fs = FakeFileSystem()
        let result = makeService(fs).trash([DeleteItem(path: "/Users/test/Downloads/old.zip")])
        XCTAssertEqual(result.trashed, ["/Users/test/Downloads/old.zip"])
        XCTAssertTrue(result.failed.isEmpty)
        XCTAssertEqual(fs.trashedPaths, ["/Users/test/Downloads/old.zip"])
        XCTAssertTrue(fs.removedPaths.isEmpty, "must never permanently delete")
    }

    func testProtectedPathIsRefused() {
        let fs = FakeFileSystem()
        let result = makeService(fs).trash([DeleteItem(path: "/Users/test/.ssh/id_ed25519")])
        XCTAssertTrue(result.trashed.isEmpty)
        XCTAssertEqual(result.failed.first?.path, "/Users/test/.ssh/id_ed25519")
        XCTAssertTrue(fs.trashedPaths.isEmpty)
        XCTAssertTrue(fs.removedPaths.isEmpty)
    }

    func testMultiSelectWithOneFullDiskFailure() {
        let fs = FakeFileSystem()
        fs.failTrashFor = ["/Users/test/big.bin"]
        let result = makeService(fs).trash([
            DeleteItem(path: "/Users/test/a.bin"),
            DeleteItem(path: "/Users/test/big.bin"),
            DeleteItem(path: "/Users/test/c.bin"),
        ])
        XCTAssertEqual(result.trashed, ["/Users/test/a.bin", "/Users/test/c.bin"])
        XCTAssertEqual(result.failed.count, 1)
        XCTAssertEqual(result.failed.first?.message, "Couldn't move to Trash — disk full")
    }

    func testReclaimHonestyForHardLinkAndOffloaded() {
        let fs = FakeFileSystem()
        let preview = makeService(fs).preview([
            // one of two links selected — the other lives outside the selection
            DeleteItem(path: "/Users/test/link", allocatedSize: 1000,
                       resourceIdentifierHash: 7, hasUnselectedSibling: true),
            // offloaded placeholder — frees ~nothing
            DeleteItem(path: "/Users/test/cloud", allocatedSize: 0, isOffloaded: true),
            // a normal file actually reclaims
            DeleteItem(path: "/Users/test/real.bin", allocatedSize: 500),
        ])
        XCTAssertEqual(preview.reclaimEstimate, 500)
        XCTAssertEqual(preview.itemCount, 3)
        XCTAssertTrue(preview.warnings.contains(.nonReclaimable(path: "/Users/test/cloud")))
    }

    func testWithinSelectionDuplicateLinksCountOnce() {
        let fs = FakeFileSystem()
        let preview = makeService(fs).preview([
            DeleteItem(path: "/Users/test/x", allocatedSize: 800, resourceIdentifierHash: 9),
            DeleteItem(path: "/Users/test/y", allocatedSize: 800, resourceIdentifierHash: 9),
        ])
        XCTAssertEqual(preview.reclaimEstimate, 800, "both links selected ⇒ count storage once")
    }

    func testEmptySelectionIsNoOp() {
        let fs = FakeFileSystem()
        let result = makeService(fs).trash([])
        XCTAssertTrue(result.trashed.isEmpty)
        XCTAssertTrue(result.failed.isEmpty)
    }
}
