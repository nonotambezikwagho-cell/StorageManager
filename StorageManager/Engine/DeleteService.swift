import Foundation

/// One item the user wants to delete. The caller (which holds the scan) supplies
/// the hard-link/clone context the service needs for an honest reclaim estimate.
struct DeleteItem: Equatable {
    let path: String
    var allocatedSize: Int64 = 0
    var resourceIdentifierHash: Int? = nil
    var isOffloaded: Bool = false
    /// Another link/clone to the same storage exists OUTSIDE this selection, so
    /// trashing this item frees nothing until that one goes too.
    var hasUnselectedSibling: Bool = false

    var url: URL { URL(fileURLWithPath: path) }
}

enum DeleteWarning: Equatable {
    case protectedPath(path: String)
    case packageInternal(path: String, root: String)
    case nonReclaimable(path: String)
}

struct DeletePreview: Equatable {
    var itemCount: Int
    /// Bytes that will actually be reclaimed once Trash is emptied — hard-link,
    /// clone, and offloaded aware. Never over-promises (B1/M1).
    var reclaimEstimate: Int64
    var warnings: [DeleteWarning]
}

struct DeleteFailure: Equatable {
    let path: String
    let message: String
}

struct DeleteResult: Equatable {
    var trashed: [String]
    var failed: [DeleteFailure]
}

/// The safety core (U4). Moves items to Trash only — never permanent — and
/// refuses PathGuard-protected paths before they can be touched.
struct DeleteService {
    private let fs: FileSystem
    private let pathGuard: PathGuard

    init(fileSystem: FileSystem, pathGuard: PathGuard) {
        self.fs = fileSystem
        self.pathGuard = pathGuard
    }

    func preview(_ items: [DeleteItem]) -> DeletePreview {
        var warnings: [DeleteWarning] = []
        var reclaim: Int64 = 0
        var counted = Set<Int>()

        for item in items {
            switch pathGuard.evaluate(item.url) {
            case .allowed:
                break
            case .denylisted:
                warnings.append(.protectedPath(path: item.path))
            case .packageInternal(let root):
                warnings.append(.packageInternal(path: item.path, root: root))
            }

            if item.isOffloaded {
                warnings.append(.nonReclaimable(path: item.path))
                continue // placeholder frees ~nothing
            }
            if item.hasUnselectedSibling {
                continue // another link keeps the storage alive
            }
            if let rid = item.resourceIdentifierHash {
                if counted.contains(rid) { continue }
                counted.insert(rid)
            }
            reclaim += item.allocatedSize
        }
        return DeletePreview(itemCount: items.count, reclaimEstimate: reclaim, warnings: warnings)
    }

    /// Moves items to Trash. Protected paths are refused (defense in depth).
    /// One failure never aborts the batch.
    func trash(_ items: [DeleteItem]) -> DeleteResult {
        var trashed: [String] = []
        var failed: [DeleteFailure] = []

        for item in items {
            guard pathGuard.isAllowed(item.url) else {
                failed.append(DeleteFailure(path: item.path, message: "Protected path — not removed"))
                continue
            }
            do {
                _ = try fs.trashItem(at: item.url)
                trashed.append(item.path)
            } catch {
                let outOfSpace = (error as? CocoaError)?.code == .fileWriteOutOfSpace
                failed.append(DeleteFailure(
                    path: item.path,
                    message: outOfSpace ? "Couldn't move to Trash — disk full" : "Couldn't move to Trash"
                ))
            }
        }
        return DeleteResult(trashed: trashed, failed: failed)
    }
}
