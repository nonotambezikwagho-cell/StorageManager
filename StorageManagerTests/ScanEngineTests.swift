import XCTest
@testable import StorageManager

final class ScanEngineTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/test")

    private func makeEngine(_ fs: FakeFileSystem) -> ScanEngine {
        ScanEngine(fileSystem: fs, pathGuard: PathGuard(home: home))
    }

    func testRollsUpFolderSizes() async throws {
        let fs = FakeFileSystem()
        fs.addDir("/Users/test/root", children: ["/Users/test/root/a.bin", "/Users/test/root/sub"])
        fs.addFile("/Users/test/root/a.bin", size: 100)
        fs.addDir("/Users/test/root/sub", children: ["/Users/test/root/sub/b.bin"])
        fs.addFile("/Users/test/root/sub/b.bin", size: 250)

        let node = try await makeEngine(fs).scan(URL(fileURLWithPath: "/Users/test/root"))
        XCTAssertEqual(node.allocatedSize, 350)
        XCTAssertEqual(node.children?.first?.path, "/Users/test/root/sub") // largest first (250)
    }

    func testHardLinkAndCloneCountedOnce() async throws {
        let fs = FakeFileSystem()
        fs.addDir("/Users/test/root", children: ["/Users/test/root/x", "/Users/test/root/y"])
        fs.addFile("/Users/test/root/x", size: 1000, rid: 42)
        fs.addFile("/Users/test/root/y", size: 1000, rid: 42) // same storage identity

        let node = try await makeEngine(fs).scan(URL(fileURLWithPath: "/Users/test/root"))
        XCTAssertEqual(node.allocatedSize, 1000, "shared storage counts once")
    }

    func testOffloadedFileMarkedFromBatchWithoutPerFileStat() async throws {
        let fs = FakeFileSystem()
        fs.addDir("/Users/test/root", children: ["/Users/test/root/cloud.key"])
        fs.addFile("/Users/test/root/cloud.key", size: 0, offloaded: true)

        let node = try await makeEngine(fs).scan(URL(fileURLWithPath: "/Users/test/root"))
        let child = try XCTUnwrap(node.children?.first)
        XCTAssertTrue(child.isOffloaded)
        // The offloaded flag came from the batched listing — no separate per-file stat.
        XCTAssertFalse(fs.metadataCalls.contains("/Users/test/root/cloud.key"))
    }

    func testBatchedListingMeansNoPerFileStat() async throws {
        let fs = FakeFileSystem()
        fs.addDir("/Users/test/root", children: ["/Users/test/root/a", "/Users/test/root/sub"])
        fs.addFile("/Users/test/root/a", size: 1)
        fs.addDir("/Users/test/root/sub", children: ["/Users/test/root/sub/b"])
        fs.addFile("/Users/test/root/sub/b", size: 2)

        _ = try await makeEngine(fs).scan(URL(fileURLWithPath: "/Users/test/root"))
        // Fix #1: only the root uses a separate stat; every other item's size
        // comes from one batched listing per directory.
        XCTAssertEqual(fs.metadataCalls, ["/Users/test/root"])
        XCTAssertEqual(Set(fs.entriesCalls), ["/Users/test/root", "/Users/test/root/sub"])
    }

    func testPermissionDeniedSubtreeSkippedButScanCompletes() async throws {
        let fs = FakeFileSystem()
        fs.addDir("/Users/test/root", children: ["/Users/test/root/ok.bin", "/Users/test/root/secret"])
        fs.addFile("/Users/test/root/ok.bin", size: 10)
        fs.addDir("/Users/test/root/secret", children: [], denyContents: true)

        let node = try await makeEngine(fs).scan(URL(fileURLWithPath: "/Users/test/root"))
        XCTAssertEqual(node.allocatedSize, 10)
        let secret = try XCTUnwrap(node.children?.first { $0.name == "secret" })
        XCTAssertTrue(secret.readError)
    }

    func testDenylistedChildExcludedFromTree() async throws {
        let fs = FakeFileSystem()
        fs.addDir("/Users/test/root", children: ["/Users/test/root/.ssh", "/Users/test/root/doc.txt"])
        fs.addDir("/Users/test/root/.ssh", children: [])
        fs.addFile("/Users/test/root/doc.txt", size: 5)
        // Guard built against /Users/test, so /Users/test/root/.ssh is NOT denylisted
        // (denylist is ~/.ssh); use the real home denylist path instead.
        fs.addDir("/Users/test/.ssh", children: ["/Users/test/.ssh/id"])
        fs.addFile("/Users/test/.ssh/id", size: 999)
        fs.addDir("/Users/test/home", children: ["/Users/test/.ssh", "/Users/test/home/doc.txt"])
        fs.addFile("/Users/test/home/doc.txt", size: 5)

        let node = try await makeEngine(fs).scan(URL(fileURLWithPath: "/Users/test/home"))
        XCTAssertNil(node.children?.first { $0.name == ".ssh" }, "denylisted path excluded")
        XCTAssertEqual(node.allocatedSize, 5)
    }

    func testCancellationThrows() async throws {
        let fs = FakeFileSystem()
        fs.addDir("/Users/test/root", children: ["/Users/test/root/a"])
        fs.addFile("/Users/test/root/a", size: 1)
        let engine = makeEngine(fs)

        let task = Task { try await engine.scan(URL(fileURLWithPath: "/Users/test/root")) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch is CancellationError {
            // expected
        }
    }
}
