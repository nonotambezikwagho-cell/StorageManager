import Foundation
import AppKit

/// Metadata-only file-system seam (KTD5).
///
/// Deliberately exposes NO content-reading API, so the engine can never open a
/// sensitive file's bytes. The single permanent-delete primitive lives here in
/// the live wrapper and nowhere else — `permanentlyRemove` is called only by
/// `TrashService` (enforced by `BuildGuardTests` + the DeleteService spy test).
protocol FileSystem {
    func contentsOfDirectory(at url: URL, keys: [URLResourceKey]) throws -> [URL]
    func resourceValues(for url: URL, keys: Set<URLResourceKey>) throws -> URLResourceValues
    func trashItem(at url: URL) throws -> URL
    func permanentlyRemove(at url: URL) throws
    func homeDirectory() -> URL
    func trashDirectory() -> URL
    func runningAppBundleIDs() -> Set<String>
    func appIsInstalled(bundleID: String) -> Bool
}

/// Concrete `FileManager`/`NSWorkspace`-backed implementation.
struct LiveFileSystem: FileSystem {
    private let fm = FileManager.default

    func contentsOfDirectory(at url: URL, keys: [URLResourceKey]) throws -> [URL] {
        try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [])
    }

    func resourceValues(for url: URL, keys: Set<URLResourceKey>) throws -> URLResourceValues {
        try url.resourceValues(forKeys: keys)
    }

    func trashItem(at url: URL) throws -> URL {
        var resulting: NSURL?
        try fm.trashItem(at: url, resultingItemURL: &resulting)
        return (resulting as URL?) ?? url
    }

    /// The only permanent-delete primitive in the app. Allowlisted in BuildGuardTests.
    func permanentlyRemove(at url: URL) throws {
        try fm.removeItem(at: url)
    }

    func homeDirectory() -> URL { fm.homeDirectoryForCurrentUser }

    func trashDirectory() -> URL {
        fm.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)
    }

    func runningAppBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
    }

    func appIsInstalled(bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }
}
