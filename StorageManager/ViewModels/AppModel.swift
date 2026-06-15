import Foundation
import SwiftUI

struct VolumeInfo: Equatable {
    var capacity: Int64
    var available: Int64
    var purgeable: Int64
    var trashSize: Int64
}

/// A confirmation request handed to `DeleteConfirmationView`.
struct PendingDeletion: Identifiable {
    let id = UUID()
    let title: String
    let items: [DeleteItem]
    let reclaim: Int64
    let warnings: [DeleteWarning]
}

/// Central coordinator wiring the engine services to the SwiftUI UI
/// (U3 browse, U6 junk, U7 onboarding, plus Trash reclaim).
@MainActor
final class AppModel: ObservableObject {
    enum Section: Hashable { case browse, junk, trash }

    @Published var section: Section = .browse
    @Published var fdaGranted: Bool

    // Browse
    @Published var rootNode: FileNode?
    @Published var isScanning = false
    @Published var scanStatus = ""
    @Published var browseSelection: Set<String> = []

    // Junk
    @Published var junkCategories: [JunkCategory] = []
    @Published var enabledJunkIDs: Set<String> = []
    @Published var includeHeuristicJunk = false
    @Published var isScanningJunk = false

    // Trash
    @Published var trashEntries: [TrashEntry] = []
    @Published var trashSelection: Set<String> = []

    // Honest accounting + flow
    @Published var volume: VolumeInfo?
    @Published var pending: PendingDeletion?
    @Published var toast: String?

    private let fs: FileSystem
    private let home: URL
    private let pathGuard: PathGuard
    private let scanEngine: ScanEngine
    private let deleteService: DeleteService
    private let junkScanner: JunkScanner
    private let trashService: TrashService

    init(fileSystem: FileSystem = LiveFileSystem()) {
        self.fs = fileSystem
        let home = fileSystem.homeDirectory()
        self.home = home
        let guardrail = PathGuard(home: home)
        self.pathGuard = guardrail
        self.scanEngine = ScanEngine(fileSystem: fileSystem, pathGuard: guardrail)
        self.deleteService = DeleteService(fileSystem: fileSystem, pathGuard: guardrail)
        self.junkScanner = JunkScanner(fileSystem: fileSystem, pathGuard: guardrail, home: home)
        self.trashService = TrashService(fileSystem: fileSystem)
        self.fdaGranted = FullDiskAccess.isGranted(home: home)
    }

    var homeURL: URL { home }

    // MARK: - Browse

    func scanHome() async { await scan(home) }

    func scan(_ url: URL) async {
        isScanning = true
        scanStatus = "Scanning…"
        defer { isScanning = false }
        do {
            let node = try await scanEngine.scan(url, maxChildrenPerFolder: 200) { progress in
                Task { @MainActor in self.scanStatus = "Scanned \(progress.itemsScanned) items" }
            }
            rootNode = node
            scanStatus = "\(node.name) · \(ByteFormatting.string(node.allocatedSize))"
        } catch {
            scanStatus = "Scan cancelled"
        }
        browseSelection.removeAll()
        refreshVolume()
        refreshTrash()
    }

    func requestBrowseDeletion() {
        guard let root = rootNode else { return }
        let nodes = collect(root) { browseSelection.contains($0.path) }
        let items = nodes.map {
            DeleteItem(path: $0.path, allocatedSize: $0.allocatedSize, isOffloaded: $0.isOffloaded)
        }
        present(items, title: "Move \(items.count) item\(items.count == 1 ? "" : "s") to Trash?")
    }

    // MARK: - Junk

    func scanJunk() async {
        isScanningJunk = true
        defer { isScanningJunk = false }
        let cats = junkScanner.scan(includeHeuristicTier: includeHeuristicJunk)
        junkCategories = cats
        enabledJunkIDs = Set(cats.filter(\.defaultEnabled).map(\.id))
    }

    var junkPendingTotal: Int64 {
        junkCategories.filter { enabledJunkIDs.contains($0.id) }.reduce(0) { $0 + $1.totalSize }
    }

    func requestJunkCleanup() {
        let items = junkCategories
            .filter { enabledJunkIDs.contains($0.id) }
            .flatMap { $0.items }
            .map { DeleteItem(path: $0.path, allocatedSize: $0.size) }
        guard !items.isEmpty else { return }
        present(items, title: "Move \(items.count) junk item\(items.count == 1 ? "" : "s") to Trash?")
    }

    // MARK: - Confirmation (shared by browse + junk)

    private func present(_ items: [DeleteItem], title: String) {
        guard !items.isEmpty else { return }
        let preview = deleteService.preview(items)
        pending = PendingDeletion(title: title, items: items,
                                  reclaim: preview.reclaimEstimate, warnings: preview.warnings)
    }

    func confirmPendingDeletion() {
        guard let pending else { return }
        let result = deleteService.trash(pending.items)
        self.pending = nil
        toast = trashToast(result)
        browseSelection.removeAll()
        refreshTrash()
        refreshVolume()
    }

    func cancelPendingDeletion() { pending = nil }

    private func trashToast(_ result: DeleteResult) -> String {
        if result.failed.isEmpty {
            return "Moved \(result.trashed.count) item\(result.trashed.count == 1 ? "" : "s") to Trash · Undo in Trash"
        }
        return "Moved \(result.trashed.count), \(result.failed.count) couldn't be moved"
    }

    // MARK: - Trash reclaim

    func refreshTrash() {
        trashEntries = trashService.contents()
        trashSelection = trashSelection.filter { path in trashEntries.contains { $0.path == path } }
    }

    var trashSelectedSize: Int64 {
        trashEntries.filter { trashSelection.contains($0.path) }.reduce(0) { $0 + $1.size }
    }

    /// The permanent, explicit reclaim action. Caller must have confirmed.
    func emptySelectedTrash() {
        let result = trashService.emptySelected(Array(trashSelection), confirmed: true)
        toast = "Permanently removed \(result.removed.count) item\(result.removed.count == 1 ? "" : "s")"
        trashSelection.removeAll()
        refreshTrash()
        refreshVolume()
    }

    // MARK: - Volume

    func refreshVolume() {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        let values = try? home.resourceValues(forKeys: keys)
        let capacity = Int64(values?.volumeTotalCapacity ?? 0)
        let available = Int64(values?.volumeAvailableCapacity ?? 0)
        let important = values?.volumeAvailableCapacityForImportantUsage ?? 0
        let purgeable = max(0, important - available)
        volume = VolumeInfo(capacity: capacity, available: available,
                            purgeable: purgeable, trashSize: trashService.totalSize())
    }

    // MARK: - FDA

    func recheckFDA() { fdaGranted = FullDiskAccess.isGranted(home: home) }

    // MARK: - Helpers

    private func collect(_ node: FileNode, where predicate: (FileNode) -> Bool) -> [FileNode] {
        var out: [FileNode] = []
        if predicate(node) { out.append(node) }
        for child in node.children ?? [] {
            out.append(contentsOf: collect(child, where: predicate))
        }
        return out
    }
}
