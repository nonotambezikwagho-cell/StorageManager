import Foundation
import AppKit

/// Full Disk Access detection + onboarding helpers (U7 / KTD1).
///
/// FDA can't be deep-linked-to-add and only takes effect after the app is quit
/// and relaunched (TCC caches the grant at launch), so the onboarding flow drives
/// the user to System Settings and then offers a relaunch.
enum FullDiskAccess {
    /// Probe a canonically TCC-gated path. A successful read ⇒ granted.
    static func isGranted(home: URL) -> Bool {
        let probe = home
            .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
        let fd = open(probe.path, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return true
        }
        // EPERM/EACCES ⇒ explicitly denied. Any other errno (e.g. ENOENT on an
        // unusual setup) is treated conservatively as "not granted".
        return false
    }

    /// Open the Privacy & Security → Full Disk Access pane (best-effort only —
    /// macOS cannot pre-add the app for the user).
    static func openSettingsPane() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Relaunch the app so a freshly granted FDA takes effect.
    static func relaunch() {
        let bundleURL = Bundle.main.bundleURL
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", bundleURL.path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
