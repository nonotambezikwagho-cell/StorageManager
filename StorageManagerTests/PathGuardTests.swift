import XCTest
@testable import StorageManager

final class PathGuardTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/test")
    private lazy var guardUnderTest = PathGuard(home: home)

    func testDenylistedPrefixesAreRejected() {
        let cases = [
            "/Users/test/Library/Keychains/login.keychain-db",
            "/Users/test/Library/Cookies/Cookies.binarycookies",
            "/Users/test/Library/Mail/V10/inbox",
            "/Users/test/.ssh/id_ed25519",
            "/Users/test/.gnupg/secring.gpg",
            "/Users/test/.aws/credentials",
            "/System/Library/Frameworks",
        ]
        for path in cases {
            let verdict = guardUnderTest.evaluate(URL(fileURLWithPath: path))
            guard case .denylisted = verdict else {
                return XCTFail("expected denylisted for \(path), got \(verdict)")
            }
        }
    }

    func testDescendantOfDenylistedDirIsRejected() {
        let v = guardUnderTest.evaluate(URL(fileURLWithPath: "/Users/test/.ssh/keys/work/id_rsa"))
        guard case .denylisted = v else { return XCTFail("expected denylisted, got \(v)") }
    }

    func testPackageInternalIsBlockedButRootIsAllowed() {
        let internalFile = URL(fileURLWithPath: "/Users/test/Pictures/My.photoslibrary/originals/2024/IMG.jpg")
        if case let .packageInternal(root) = guardUnderTest.evaluate(internalFile) {
            XCTAssertEqual(root, "/Users/test/Pictures/My.photoslibrary")
        } else {
            XCTFail("expected packageInternal")
        }

        let root = URL(fileURLWithPath: "/Users/test/Pictures/My.photoslibrary")
        XCTAssertEqual(guardUnderTest.evaluate(root), .allowed,
                       "the package root itself may be trashed as a unit")
    }

    func testTimeMachineSnapshotPathRejected() {
        let v = guardUnderTest.evaluate(URL(fileURLWithPath: "/Volumes/.timemachine/snap/data"))
        guard case .denylisted = v else { return XCTFail("expected denylisted, got \(v)") }
    }

    func testOrdinaryUserFileIsAllowed() {
        XCTAssertTrue(guardUnderTest.isAllowed(URL(fileURLWithPath: "/Users/test/Documents/report.pdf")))
        XCTAssertTrue(guardUnderTest.isAllowed(URL(fileURLWithPath: "/Users/test/Downloads/big.zip")))
    }
}
