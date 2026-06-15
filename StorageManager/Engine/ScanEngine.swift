import Foundation

struct ScanProgress: Equatable {
    var itemsScanned: Int
    var bytesScanned: Int64
}

/// Thread-safe accumulator shared across the concurrent scan tasks: running
/// totals, a global hard-link/clone dedupe set, and throttled progress.
final class ScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var items = 0
    private var bytes: Int64 = 0
    private var seen = Set<Int>()
    private let progress: ((ScanProgress) -> Void)?

    init(progress: ((ScanProgress) -> Void)?) { self.progress = progress }

    /// True the first time a storage identity is seen (so later hard-links /
    /// clones count zero). Global across all tasks ⇒ correct dedupe.
    func firstSeen(_ rid: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return seen.insert(rid).inserted
    }

    func add(items deltaItems: Int, bytes deltaBytes: Int64) {
        lock.lock()
        items += deltaItems
        bytes += deltaBytes
        let report = items % 4_000 == 0
        let snapshot = ScanProgress(itemsScanned: items, bytesScanned: bytes)
        lock.unlock()
        if report { progress?(snapshot) }
    }
}

/// Builds a memory-bounded `FileNode` tree with accurate, rolled-up on-disk
/// sizes (U2 / KTD3).
///
/// Performance: a single batched `entries(of:)` per directory (names + sizes in
/// one listing, no per-file `stat`), and the top two levels are walked
/// concurrently across cores via task groups. Dedupe is global and cancellation
/// is honored throughout.
actor ScanEngine {
    private let fs: FileSystem
    private let pathGuard: PathGuard

    /// Levels that fan out across cores. The top of a Home folder (Library,
    /// Documents, …) and their immediate children are where the bulk lives, so
    /// parallelizing those two levels keeps every core busy without spawning an
    /// unbounded number of tasks deep in the tree.
    private static let parallelDepth = 2

    init(fileSystem: FileSystem, pathGuard: PathGuard) {
        self.fs = fileSystem
        self.pathGuard = pathGuard
    }

    func scan(
        _ root: URL,
        maxChildrenPerFolder: Int = .max,
        progress: (@Sendable (ScanProgress) -> Void)? = nil
    ) async throws -> FileNode {
        await Task.yield()
        try Task.checkCancellation()

        let counter = ScanCounter(progress: progress)
        guard let rootMeta = try? fs.metadata(for: root) else {
            return FileNode(path: root.path, isDirectory: true, allocatedSize: 0, children: [], readError: true)
        }
        let rootEntry = DirectoryEntry(url: root, metadata: rootMeta)
        let node = try await Self.node(
            rootEntry, depth: 0,
            fs: fs, pathGuard: pathGuard,
            maxChildren: maxChildrenPerFolder, counter: counter
        )
        return node ?? FileNode(path: root.path, isDirectory: true, allocatedSize: 0, children: [], readError: true)
    }

    nonisolated private static func node(
        _ entry: DirectoryEntry,
        depth: Int,
        fs: FileSystem,
        pathGuard: PathGuard,
        maxChildren: Int,
        counter: ScanCounter
    ) async throws -> FileNode? {
        try Task.checkCancellation()

        switch pathGuard.evaluate(entry.url) {
        case .allowed: break
        case .denylisted, .packageInternal: return nil
        }

        let meta = entry.metadata
        if !meta.isDirectory {
            var size = meta.allocatedSize
            if let rid = meta.resourceIdentifierHash, !counter.firstSeen(rid) { size = 0 }
            counter.add(items: 1, bytes: size)
            return FileNode(path: entry.url.path, isDirectory: false,
                            allocatedSize: size, isOffloaded: meta.isOffloaded)
        }

        let childEntries: [DirectoryEntry]
        do {
            childEntries = try fs.entries(of: entry.url)
        } catch {
            return FileNode(path: entry.url.path, isDirectory: true, allocatedSize: 0, readError: true)
        }
        counter.add(items: 1, bytes: 0)

        var children: [FileNode] = []
        if depth < parallelDepth {
            try await withThrowingTaskGroup(of: FileNode?.self) { group in
                for child in childEntries {
                    group.addTask {
                        try await node(child, depth: depth + 1, fs: fs, pathGuard: pathGuard,
                                       maxChildren: maxChildren, counter: counter)
                    }
                }
                for try await result in group {
                    if let result { children.append(result) }
                }
            }
        } else {
            for child in childEntries {
                if let result = try await node(child, depth: depth + 1, fs: fs, pathGuard: pathGuard,
                                               maxChildren: maxChildren, counter: counter) {
                    children.append(result)
                }
            }
        }

        let total = children.reduce(0) { $0 + $1.allocatedSize }
        children.sort { $0.allocatedSize > $1.allocatedSize }
        if maxChildren < children.count {
            children = Array(children.prefix(maxChildren))
        }
        return FileNode(path: entry.url.path, isDirectory: true, allocatedSize: total, children: children)
    }
}
