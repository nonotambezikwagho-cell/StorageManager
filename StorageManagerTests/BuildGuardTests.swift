import XCTest

/// Realizes KTD2's build-time gate as a test: the permanent-delete primitives
/// (`.removeItem(` / `unlink(`) may appear ONLY in FileSystem.swift. Any other
/// source file containing them fails the build.
final class BuildGuardTests: XCTestCase {
    func testNoPermanentDeletePrimitiveOutsideFileSystem() throws {
        let thisFile = URL(fileURLWithPath: #filePath)
        // .../StorageManagerTests/BuildGuardTests.swift -> repo root
        let repoRoot = thisFile.deletingLastPathComponent().deletingLastPathComponent()
        let sources = repoRoot.appendingPathComponent("StorageManager")

        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: sources, includingPropertiesForKeys: nil) else {
            return XCTFail("could not enumerate \(sources.path)")
        }

        let allowed = "FileSystem.swift"
        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let hasRemoveItem = text.contains(".removeItem(")
            let hasUnlink = text.range(of: #"\bunlink\("#, options: .regularExpression) != nil
            if (hasRemoveItem || hasUnlink) && url.lastPathComponent != allowed {
                offenders.append(url.lastPathComponent)
            }
        }
        XCTAssertTrue(offenders.isEmpty,
                      "permanent-delete primitive found outside \(allowed): \(offenders)")
    }
}
