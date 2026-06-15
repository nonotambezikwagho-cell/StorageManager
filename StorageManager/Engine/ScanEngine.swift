import Foundation

struct ScanProgress: Equatable {
    var itemsScanned: Int
    var bytesScanned: Int64
}

/// Builds a memory-bounded `FileNode` tree with accurate, rolled-up on-disk
/// sizes (U2 / KTD3). Runs off the main thread as an `actor`, dedupes hard-links
/// and APFS clones, marks iCloud-offloaded items, skips PathGuard-protected and
/// permission-denied subtrees, and honors cancellation.
actor ScanEngine {
    private let fs: FileSystem
    private let pathGuard: PathGuard

    init(fileSystem: FileSystem, pathGuard: PathGuard) {
        self.fs = fileSystem
        self.pathGuard = pathGuard
    }

    /// - Parameter maxChildrenPerFolder: keep only the N largest children per
    ///   folder in the returned tree (sizes still roll up from ALL children).
    func scan(
        _ root: URL,
        maxChildrenPerFolder: Int = .max,
        progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) async throws -> FileNode {
        await Task.yield()
        try Task.checkCancellation()

        var seen = Set<Int>()
        var counter = ScanProgress(itemsScanned: 0, bytesScanned: 0)

        func build(_ url: URL) throws -> FileNode? {
            try Task.checkCancellation()

            switch pathGuard.evaluate(url) {
            case .allowed:
                break
            case .denylisted, .packageInternal:
                return nil // never present protected paths in the tree
            }

            guard let meta = try? fs.metadata(for: url) else {
                return FileNode(path: url.path, isDirectory: false, readError: true)
            }

            if !meta.isDirectory {
                var size = meta.allocatedSize
                if let rid = meta.resourceIdentifierHash {
                    if seen.contains(rid) { size = 0 } else { seen.insert(rid) }
                }
                counter.itemsScanned += 1
                counter.bytesScanned += size
                progress?(counter)
                return FileNode(
                    path: url.path,
                    isDirectory: false,
                    allocatedSize: size,
                    isOffloaded: meta.isOffloaded
                )
            }

            // Directory
            let entries: [URL]
            do {
                entries = try fs.contentsOfDirectory(at: url)
            } catch {
                return FileNode(path: url.path, isDirectory: true, allocatedSize: 0, readError: true)
            }

            var children: [FileNode] = []
            var total: Int64 = 0
            for child in entries {
                try Task.checkCancellation()
                if let node = try build(child) {
                    children.append(node)
                    total += node.allocatedSize
                }
            }
            children.sort { $0.allocatedSize > $1.allocatedSize }
            if maxChildrenPerFolder < children.count {
                children = Array(children.prefix(maxChildrenPerFolder))
            }
            counter.itemsScanned += 1
            progress?(counter)
            return FileNode(path: url.path, isDirectory: true, allocatedSize: total, children: children)
        }

        guard let node = try build(root) else {
            // Root itself protected — return an empty, flagged node.
            return FileNode(path: root.path, isDirectory: true, allocatedSize: 0, children: [], readError: true)
        }
        return node
    }
}
