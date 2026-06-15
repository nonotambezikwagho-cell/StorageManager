import Foundation
import AppKit

/// Lightweight, mockable metadata for one item. Populated by `LiveFileSystem`
/// from `URLResourceValues` (metadata-only — reading these keys never faults an
/// iCloud download, KTD6).
struct FileMetadata: Equatable {
    var isDirectory: Bool
    /// On-disk allocated size for files; directories report 0 (the engine rolls up).
    var allocatedSize: Int64
    /// Identity for hard-link / APFS-clone dedupe (`.fileResourceIdentifierKey`).
    /// Equal values ⇒ same underlying storage; nil for directories.
    var resourceIdentifierHash: Int?
    /// iCloud-offloaded placeholder (dataless) — visible, not freed by deleting.
    var isOffloaded: Bool
    /// When the item was added to its directory (`.addedToDirectoryDateKey`),
    /// used by the Downloads-by-age junk tier. nil if unavailable.
    var addedDate: Date? = nil
}

/// One directory child plus its metadata, returned together by `entries(of:)`
/// so the scan never makes a second per-file `stat` round-trip.
struct DirectoryEntry {
    let url: URL
    let metadata: FileMetadata
}

/// Metadata-only file-system seam (KTD5).
///
/// Exposes NO content-reading API, so the engine can never open a sensitive
/// file's bytes. The single permanent-delete primitive lives in the live wrapper
/// and nowhere else — `permanentlyRemove` is called only by `TrashService`
/// (enforced by `BuildGuardTests` + the DeleteService spy test).
protocol FileSystem {
    func contentsOfDirectory(at url: URL) throws -> [URL]
    /// Lists a directory AND each child's metadata in a single batched call
    /// (prefetched resource keys) — the fast path for scanning.
    func entries(of directory: URL) throws -> [DirectoryEntry]
    func metadata(for url: URL) throws -> FileMetadata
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

    private static let metadataKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey,
        .fileResourceIdentifierKey,
        .ubiquitousItemDownloadingStatusKey,
        .addedToDirectoryDateKey,
    ]

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])
    }

    func entries(of directory: URL) throws -> [DirectoryEntry] {
        // Single listing with prefetched keys — the per-child resourceValues
        // below read from that cache instead of issuing a fresh stat each.
        let urls = try fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Self.metadataKeys,
            options: []
        )
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(Self.metadataKeys))
            return DirectoryEntry(url: url, metadata: Self.parse(values))
        }
    }

    func metadata(for url: URL) throws -> FileMetadata {
        Self.parse(try url.resourceValues(forKeys: Set(Self.metadataKeys)))
    }

    private static func parse(_ values: URLResourceValues?) -> FileMetadata {
        let isDir = values?.isDirectory ?? false
        let size = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0)
        let rid = (values?.fileResourceIdentifier as? NSObject)?.hash
        var offloaded = false
        if let status = values?.ubiquitousItemDownloadingStatus {
            offloaded = (status == .notDownloaded)
        }
        return FileMetadata(
            isDirectory: isDir,
            allocatedSize: isDir ? 0 : size,
            resourceIdentifierHash: isDir ? nil : rid,
            isOffloaded: offloaded,
            addedDate: values?.addedToDirectoryDate
        )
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
