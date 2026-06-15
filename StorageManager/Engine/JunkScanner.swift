import Foundation

/// Risk tier for a junk category (KTD4). Higher tier = more caution.
enum JunkRiskTier: Int, Comparable {
    case buildOutput = 1        // regenerated automatically, always safe
    case regenerableWithCost = 2 // safe but has a cost (re-download, logout, re-index)
    case heuristic = 3          // inferred — default OFF

    static func < (lhs: JunkRiskTier, rhs: JunkRiskTier) -> Bool { lhs.rawValue < rhs.rawValue }
}

struct JunkItem: Equatable {
    let path: String
    let size: Int64
    var name: String { (path as NSString).lastPathComponent }
}

struct JunkCategory: Identifiable, Equatable {
    let id: String
    let title: String
    let tier: JunkRiskTier
    /// Honest disclosure of what clearing this costs.
    let disclosure: String
    let defaultEnabled: Bool
    var items: [JunkItem]

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
}

/// Finds known-safe-to-clean junk grouped by risk tier (U5). Allowlist-only:
/// every candidate passes `PathGuard` first. Leftover-app detection is
/// deliberately NOT in v1 (deferred — riskiest, and Containers is denylisted).
struct JunkScanner {
    private let fs: FileSystem
    private let pathGuard: PathGuard
    private let home: URL

    init(fileSystem: FileSystem, pathGuard: PathGuard, home: URL) {
        self.fs = fileSystem
        self.pathGuard = pathGuard
        self.home = home
    }

    func scan(
        includeHeuristicTier: Bool = false,
        downloadsOlderThan: TimeInterval = 30 * 86_400,
        now: Date = Date()
    ) -> [JunkCategory] {
        var categories: [JunkCategory] = []

        // Tier 1 — build output, always safe.
        categories.append(JunkCategory(
            id: "derived-data",
            title: "Xcode DerivedData",
            tier: .buildOutput,
            disclosure: "Build output. Regenerated automatically on the next build.",
            defaultEnabled: true,
            items: immediateItems(in: home.appendingPathComponent("Library/Developer/Xcode/DerivedData"))
        ))

        // Tier 2 — regenerable, but with a cost.
        categories.append(JunkCategory(
            id: "caches",
            title: "App caches",
            tier: .regenerableWithCost,
            disclosure: "Frees space, but apps may re-download data, re-index, or sign you out. Caches for running apps are skipped.",
            defaultEnabled: true,
            items: immediateItems(in: home.appendingPathComponent("Library/Caches"), excludeRunningApps: true)
        ))
        categories.append(JunkCategory(
            id: "logs",
            title: "Logs",
            tier: .regenerableWithCost,
            disclosure: "App and diagnostic logs. Safe to clear; apps recreate them.",
            defaultEnabled: true,
            items: immediateItems(in: home.appendingPathComponent("Library/Logs"))
        ))

        // Tier 3 — heuristic, default OFF, opt-in only.
        if includeHeuristicTier {
            categories.append(JunkCategory(
                id: "old-downloads",
                title: "Old downloads",
                tier: .heuristic,
                disclosure: "Items added to Downloads over 30 days ago. Review carefully — these may be files you want to keep.",
                defaultEnabled: false,
                items: oldDownloads(cutoff: now.addingTimeInterval(-downloadsOlderThan))
            ))
        }

        return categories
    }

    // MARK: - Helpers

    private func immediateItems(in dir: URL, excludeRunningApps: Bool = false) -> [JunkItem] {
        guard let children = try? fs.contentsOfDirectory(at: dir) else { return [] }
        let running = excludeRunningApps ? fs.runningAppBundleIDs() : []
        var out: [JunkItem] = []
        for child in children {
            if excludeRunningApps && running.contains(child.lastPathComponent) { continue }
            guard pathGuard.isAllowed(child) else { continue }
            out.append(JunkItem(path: child.path, size: subtreeSize(child)))
        }
        return out.sorted { $0.size > $1.size }
    }

    private func oldDownloads(cutoff: Date) -> [JunkItem] {
        let dir = home.appendingPathComponent("Downloads")
        guard let children = try? fs.contentsOfDirectory(at: dir) else { return [] }
        var out: [JunkItem] = []
        for child in children {
            guard pathGuard.isAllowed(child) else { continue }
            guard let meta = try? fs.metadata(for: child),
                  let added = meta.addedDate, added < cutoff else { continue }
            out.append(JunkItem(path: child.path, size: subtreeSize(child)))
        }
        return out.sorted { $0.size > $1.size }
    }

    private func subtreeSize(_ url: URL) -> Int64 {
        guard pathGuard.isAllowed(url) else { return 0 }
        guard let meta = try? fs.metadata(for: url) else { return 0 }
        if !meta.isDirectory { return meta.allocatedSize }
        guard let children = try? fs.contentsOfDirectory(at: url) else { return 0 }
        return children.reduce(0) { $0 + subtreeSize($1) }
    }
}
