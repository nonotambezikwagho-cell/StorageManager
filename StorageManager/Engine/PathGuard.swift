import Foundation

/// Hardcoded protection layer (KTD7). Consulted by scan, junk, and delete before
/// any path is shown as deletable or trashed. Two protections:
///   - a denylist of credential/system paths (prefix match), and
///   - a package-bundle guard so package internals can't be trashed piecemeal.
struct PathGuard {
    enum Verdict: Equatable {
        /// Safe to present and act on.
        case allowed
        /// Falls inside a protected location; `reason` is the matched prefix/label.
        case denylisted(reason: String)
        /// A strict descendant of a package bundle (`root` is the package URL path).
        case packageInternal(root: String)
    }

    private let denyPrefixes: [String]
    private let packageExtensions: Set<String>

    init(home: URL) {
        let h = home.standardizedFileURL.path
        denyPrefixes = [
            h + "/Library/Keychains",
            h + "/Library/Cookies",
            h + "/Library/Mail",
            h + "/Library/Calendars",
            h + "/Library/Reminders",
            h + "/Library/Group Containers",
            h + "/Library/Containers",
            h + "/.ssh",
            h + "/.gnupg",
            h + "/.aws",
            h + "/.config",
            "/System",
        ]
        packageExtensions = ["photoslibrary", "app", "framework", "plugin", "bundle", "sparsebundle", "sparseimage"]
    }

    func evaluate(_ url: URL) -> Verdict {
        let std = url.standardizedFileURL
        let path = std.path
        let comps = (path as NSString).pathComponents

        if comps.contains(".timemachine") || comps.contains(".MobileBackups") {
            return .denylisted(reason: "Time Machine snapshot")
        }
        for prefix in denyPrefixes where path == prefix || path.hasPrefix(prefix + "/") {
            return .denylisted(reason: prefix)
        }

        // Package guard: only INTERNAL descendants are blocked — the package root
        // itself may be trashed as one unit.
        var ancestor = std.deletingLastPathComponent()
        var safety = 0
        while ancestor.path != "/" && ancestor.path != "" && safety < 256 {
            if packageExtensions.contains(ancestor.pathExtension.lowercased()) {
                return .packageInternal(root: ancestor.path)
            }
            ancestor = ancestor.deletingLastPathComponent()
            safety += 1
        }
        return .allowed
    }

    func isAllowed(_ url: URL) -> Bool {
        if case .allowed = evaluate(url) { return true }
        return false
    }
}
