import XCTest
@testable import StorageManager

final class TrashServiceTests: XCTestCase {
    private func makeFakeWithTrash() -> FakeFileSystem {
        let fs = FakeFileSystem() // home = /Users/test, trash = /Users/test/.Trash
        let trash = "/Users/test/.Trash"
        fs.addDir(trash, children: ["\(trash)/big.zip", "\(trash)/small.txt"])
        fs.addFile("\(trash)/big.zip", size: 5000)
        fs.addFile("\(trash)/small.txt", size: 50)
        return fs
    }

    func testContentsAndTotalSize() {
        let svc = TrashService(fileSystem: makeFakeWithTrash())
        let entries = svc.contents()
        XCTAssertEqual(entries.map(\.name), ["big.zip", "small.txt"]) // largest first
        XCTAssertEqual(svc.totalSize(), 5050)
    }

    func testEmptySelectedRemovesExactlyConfirmedItems() {
        let fs = makeFakeWithTrash()
        let result = TrashService(fileSystem: fs)
            .emptySelected(["/Users/test/.Trash/big.zip"], confirmed: true)
        XCTAssertEqual(result.removed, ["/Users/test/.Trash/big.zip"])
        XCTAssertEqual(fs.removedPaths, ["/Users/test/.Trash/big.zip"])
    }

    func testUnconfirmedEmptyIsNoOp() {
        let fs = makeFakeWithTrash()
        let result = TrashService(fileSystem: fs)
            .emptySelected(["/Users/test/.Trash/big.zip"], confirmed: false)
        XCTAssertTrue(result.removed.isEmpty)
        XCTAssertTrue(fs.removedPaths.isEmpty, "no permanent delete without confirmation")
    }

    func testEmptySelectionIsNoOp() {
        let fs = makeFakeWithTrash()
        let result = TrashService(fileSystem: fs).emptySelected([], confirmed: true)
        XCTAssertTrue(result.removed.isEmpty)
        XCTAssertTrue(fs.removedPaths.isEmpty)
    }

    func testRemoveFailureReportedPerItem() {
        let fs = makeFakeWithTrash()
        fs.failRemoveFor = ["/Users/test/.Trash/big.zip"]
        let result = TrashService(fileSystem: fs).emptySelected(
            ["/Users/test/.Trash/big.zip", "/Users/test/.Trash/small.txt"], confirmed: true)
        XCTAssertEqual(result.removed, ["/Users/test/.Trash/small.txt"])
        XCTAssertEqual(result.failed.first?.path, "/Users/test/.Trash/big.zip")
    }
}
