import XCTest
@testable import StorageManager

final class JunkScannerTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/test")

    private func makeScanner(_ fs: FakeFileSystem) -> JunkScanner {
        JunkScanner(fileSystem: fs, pathGuard: PathGuard(home: home), home: home)
    }

    private func category(_ cats: [JunkCategory], _ id: String) -> JunkCategory? {
        cats.first { $0.id == id }
    }

    func testDerivedDataTierOneSizedAndDefaultOn() {
        let fs = FakeFileSystem()
        let dd = "/Users/test/Library/Developer/Xcode/DerivedData"
        fs.addDir(dd, children: ["\(dd)/AppA-xyz"])
        fs.addDir("\(dd)/AppA-xyz", children: ["\(dd)/AppA-xyz/build.o"])
        fs.addFile("\(dd)/AppA-xyz/build.o", size: 4096)

        let derived = try! XCTUnwrap(category(makeScanner(fs).scan(), "derived-data"))
        XCTAssertEqual(derived.tier, .buildOutput)
        XCTAssertTrue(derived.defaultEnabled)
        XCTAssertEqual(derived.totalSize, 4096)
    }

    func testCachesExcludeRunningAppsAndCarryDisclosure() {
        let fs = FakeFileSystem()
        fs.runningApps = ["com.apple.Safari"]
        let caches = "/Users/test/Library/Caches"
        fs.addDir(caches, children: ["\(caches)/com.apple.Safari", "\(caches)/com.acme.Editor"])
        fs.addDir("\(caches)/com.apple.Safari", children: ["\(caches)/com.apple.Safari/c1"])
        fs.addFile("\(caches)/com.apple.Safari/c1", size: 9999)
        fs.addDir("\(caches)/com.acme.Editor", children: ["\(caches)/com.acme.Editor/c2"])
        fs.addFile("\(caches)/com.acme.Editor/c2", size: 100)

        let cat = try! XCTUnwrap(category(makeScanner(fs).scan(), "caches"))
        XCTAssertFalse(cat.disclosure.isEmpty)
        XCTAssertEqual(cat.items.map(\.name), ["com.acme.Editor"], "running app's cache is skipped")
        XCTAssertEqual(cat.totalSize, 100)
    }

    func testOldDownloadsDefaultOffAndDateBoundary() {
        let fs = FakeFileSystem()
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let dl = "/Users/test/Downloads"
        fs.addDir(dl, children: ["\(dl)/old.zip", "\(dl)/new.zip"])
        fs.addFile("\(dl)/old.zip", size: 50, addedDate: now.addingTimeInterval(-40 * 86_400)) // 40d old
        fs.addFile("\(dl)/new.zip", size: 70, addedDate: now.addingTimeInterval(-5 * 86_400))  // 5d old

        // Default scan: heuristic tier absent entirely.
        XCTAssertNil(category(makeScanner(fs).scan(now: now), "old-downloads"))

        // Opt-in: only the >30d item appears.
        let cat = try! XCTUnwrap(category(
            makeScanner(fs).scan(includeHeuristicTier: true, now: now), "old-downloads"))
        XCTAssertFalse(cat.defaultEnabled)
        XCTAssertEqual(cat.items.map(\.name), ["old.zip"])
    }

    func testDenylistedPathsNeverAppearAsJunk() {
        let fs = FakeFileSystem()
        // A keychain folder nested under Caches must never be surfaced.
        let caches = "/Users/test/Library/Caches"
        fs.addDir(caches, children: ["/Users/test/Library/Keychains"])
        fs.addDir("/Users/test/Library/Keychains", children: ["/Users/test/Library/Keychains/login.keychain-db"])
        fs.addFile("/Users/test/Library/Keychains/login.keychain-db", size: 1234)

        let cat = try! XCTUnwrap(category(makeScanner(fs).scan(), "caches"))
        XCTAssertTrue(cat.items.isEmpty, "denylisted path filtered out of junk")
    }
}
