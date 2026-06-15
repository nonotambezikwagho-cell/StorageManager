import Foundation

/// Human-readable byte sizes, binary (1024) units, deterministic for tests.
enum ByteFormatting {
    static func string(_ bytes: Int64) -> String {
        if bytes == 0 { return "Zero KB" }
        let units = ["bytes", "KB", "MB", "GB", "TB", "PB"]
        var value = Double(bytes)
        var idx = 0
        while value >= 1024 && idx < units.count - 1 {
            value /= 1024
            idx += 1
        }
        let rendered: String
        if value.rounded() == value {
            rendered = String(format: "%.0f", value)
        } else {
            rendered = String(format: "%.1f", value)
        }
        return "\(rendered) \(units[idx])"
    }
}
