import Foundation
@testable import StorageManager

/// In-memory `FileSystem` for tests. Build a tree with `addDir`/`addFile`, then
/// inspect recorded `trashedPaths` / `removedPaths` / `metadataCalls`.
final class FakeFileSystem: FileSystem {
    struct Entry {
        var isDirectory: Bool
        var size: Int64
        var rid: Int?
        var offloaded: Bool
        var children: [String]
        var denyContents: Bool
        var addedDate: Date?
    }

    private(set) var entries: [String: Entry] = [:]
    private(set) var metadataCalls: [String] = []
    /// Directories whose batched listing was requested (one per real directory).
    private(set) var entriesCalls: [String] = []
    private(set) var trashedPaths: [String] = []
    private(set) var removedPaths: [String] = []

    var home = URL(fileURLWithPath: "/Users/test")
    var runningApps: Set<String> = []
    var installedApps: Set<String> = []
    /// Paths that should fail to trash (e.g., simulating a full disk).
    var failTrashFor: Set<String> = []
    /// Paths that should fail to permanently remove.
    var failRemoveFor: Set<String> = []

    // MARK: Builders

    func addDir(_ path: String, children: [String] = [], denyContents: Bool = false, addedDate: Date? = nil) {
        entries[path] = Entry(isDirectory: true, size: 0, rid: nil, offloaded: false,
                              children: children, denyContents: denyContents, addedDate: addedDate)
    }

    func addFile(_ path: String, size: Int64, rid: Int? = nil, offloaded: Bool = false, addedDate: Date? = nil) {
        entries[path] = Entry(isDirectory: false, size: size, rid: rid, offloaded: offloaded,
                              children: [], denyContents: false, addedDate: addedDate)
    }

    // MARK: FileSystem

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        guard let e = entries[url.path], e.isDirectory else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        if e.denyContents { throw CocoaError(.fileReadNoPermission) }
        return e.children.map { URL(fileURLWithPath: $0) }
    }

    func entries(of directory: URL) throws -> [DirectoryEntry] {
        guard let e = entries[directory.path], e.isDirectory else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        if e.denyContents { throw CocoaError(.fileReadNoPermission) }
        entriesCalls.append(directory.path)
        // Batched listing: child metadata comes WITHOUT a separate metadata() stat.
        return e.children.compactMap { childPath in
            guard let ce = entries[childPath] else { return nil }
            return DirectoryEntry(url: URL(fileURLWithPath: childPath), metadata: FileMetadata(
                isDirectory: ce.isDirectory,
                allocatedSize: ce.isDirectory ? 0 : ce.size,
                resourceIdentifierHash: ce.isDirectory ? nil : ce.rid,
                isOffloaded: ce.offloaded,
                addedDate: ce.addedDate
            ))
        }
    }

    func metadata(for url: URL) throws -> FileMetadata {
        metadataCalls.append(url.path)
        guard let e = entries[url.path] else { throw CocoaError(.fileReadNoSuchFile) }
        return FileMetadata(
            isDirectory: e.isDirectory,
            allocatedSize: e.isDirectory ? 0 : e.size,
            resourceIdentifierHash: e.isDirectory ? nil : e.rid,
            isOffloaded: e.offloaded,
            addedDate: e.addedDate
        )
    }

    func trashItem(at url: URL) throws -> URL {
        if failTrashFor.contains(url.path) {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        trashedPaths.append(url.path)
        return home.appendingPathComponent(".Trash").appendingPathComponent(url.lastPathComponent)
    }

    func permanentlyRemove(at url: URL) throws {
        if failRemoveFor.contains(url.path) { throw CocoaError(.fileWriteNoPermission) }
        removedPaths.append(url.path)
    }

    func homeDirectory() -> URL { home }
    func trashDirectory() -> URL { home.appendingPathComponent(".Trash", isDirectory: true) }
    func runningAppBundleIDs() -> Set<String> { runningApps }
    func appIsInstalled(bundleID: String) -> Bool { installedApps.contains(bundleID) }
}
