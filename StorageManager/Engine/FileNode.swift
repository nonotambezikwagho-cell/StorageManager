import Foundation

/// A lightweight node in the scanned tree (KTD3).
///
/// Stores the path as a `String` (not a heavyweight `URL`) so a multi-million
/// node scan stays bounded in memory. `children == nil` means "not yet
/// materialized" — children are loaded lazily on expand.
struct FileNode: Identifiable, Equatable {
    let path: String
    let isDirectory: Bool
    /// On-disk allocated size (rolled up for directories).
    var allocatedSize: Int64
    /// nil = not materialized yet; non-nil (possibly empty) = scanned.
    var children: [FileNode]?
    /// iCloud-offloaded placeholder (dataless) — visible but not freed by deleting.
    var isOffloaded: Bool
    /// Subtree could not be read (permission/TCC denied).
    var readError: Bool

    init(
        path: String,
        isDirectory: Bool,
        allocatedSize: Int64 = 0,
        children: [FileNode]? = nil,
        isOffloaded: Bool = false,
        readError: Bool = false
    ) {
        self.path = path
        self.isDirectory = isDirectory
        self.allocatedSize = allocatedSize
        self.children = children
        self.isOffloaded = isOffloaded
        self.readError = readError
    }

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var url: URL { URL(fileURLWithPath: path) }
}
