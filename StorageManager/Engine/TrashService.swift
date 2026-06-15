import Foundation

struct TrashEntry: Equatable, Identifiable {
    let path: String
    let size: Int64
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
}

struct TrashEmptyResult: Equatable {
    var removed: [String]
    var failed: [DeleteFailure]
}

/// Trash inventory and the app's ONLY permanent-delete path (U8 / KTD8).
///
/// `emptySelected` is the single caller of `FileSystem.permanentlyRemove`. It is
/// gated on an explicit confirmation flag so a permanent delete can never happen
/// implicitly. Reclaiming space requires going through here.
struct TrashService {
    private let fs: FileSystem

    init(fileSystem: FileSystem) {
        self.fs = fileSystem
    }

    /// Items currently in the Trash, largest first.
    func contents() -> [TrashEntry] {
        guard let children = try? fs.contentsOfDirectory(at: fs.trashDirectory()) else { return [] }
        return children
            .map { TrashEntry(path: $0.path, size: subtreeSize($0)) }
            .sorted { $0.size > $1.size }
    }

    /// Total bytes currently sitting in the Trash — the real, one-action reclaim lever.
    func totalSize() -> Int64 {
        contents().reduce(0) { $0 + $1.size }
    }

    /// Permanently removes exactly the confirmed selection. No confirmation ⇒ no-op.
    func emptySelected(_ paths: [String], confirmed: Bool) -> TrashEmptyResult {
        guard confirmed else { return TrashEmptyResult(removed: [], failed: []) }
        var removed: [String] = []
        var failed: [DeleteFailure] = []
        for path in paths {
            do {
                try fs.permanentlyRemove(at: URL(fileURLWithPath: path))
                removed.append(path)
            } catch {
                failed.append(DeleteFailure(path: path, message: "Couldn't remove from Trash"))
            }
        }
        return TrashEmptyResult(removed: removed, failed: failed)
    }

    private func subtreeSize(_ url: URL) -> Int64 {
        guard let meta = try? fs.metadata(for: url) else { return 0 }
        if !meta.isDirectory { return meta.allocatedSize }
        guard let children = try? fs.contentsOfDirectory(at: url) else { return 0 }
        return children.reduce(0) { $0 + subtreeSize($1) }
    }
}
