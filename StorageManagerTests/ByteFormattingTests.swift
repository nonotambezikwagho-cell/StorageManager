import XCTest
@testable import StorageManager

final class ByteFormattingTests: XCTestCase {
    func testRendersExpectedStrings() {
        XCTAssertEqual(ByteFormatting.string(0), "Zero KB")
        XCTAssertEqual(ByteFormatting.string(512), "512 bytes")
        XCTAssertEqual(ByteFormatting.string(1024), "1 KB")
        XCTAssertEqual(ByteFormatting.string(1536), "1.5 KB")
        XCTAssertEqual(ByteFormatting.string(1_048_576), "1 MB")
        XCTAssertEqual(ByteFormatting.string(5_368_709_120), "5 GB")
    }
}
