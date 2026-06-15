import SwiftUI

/// Shared confirmation sheet for browse + junk deletions (U4 UI). Shows a
/// category-summary for large selections, the honest reclaim estimate, and any
/// warnings, with clear "Move to Trash" / "Cancel" actions.
struct DeleteConfirmationView: View {
    @EnvironmentObject private var model: AppModel
    let pending: PendingDeletion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(pending.title).font(.title3.weight(.semibold))

            HStack(spacing: 16) {
                summary("Items", "\(pending.items.count)")
                summary("Frees once Trash emptied", ByteFormatting.string(pending.reclaim))
            }

            if !pending.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(pending.warnings.enumerated()), id: \.offset) { _, warning in
                        Label(warningText(warning), systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }

            if pending.items.count <= 12 {
                List(pending.items, id: \.path) { item in
                    Text((item.path as NSString).lastPathComponent).lineLimit(1)
                }
                .frame(height: 160)
                .listStyle(.bordered)
            } else {
                Text("\(pending.items.count) items will move to the Trash. You can restore them from Trash until you empty it.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel") { model.cancelPendingDeletion() }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) {
                    model.confirmPendingDeletion()
                } label: {
                    Text("Move to Trash")
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func summary(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.headline).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func warningText(_ warning: DeleteWarning) -> String {
        switch warning {
        case .protectedPath(let path):
            return "Protected and will be skipped: \((path as NSString).lastPathComponent)"
        case .packageInternal(let path, _):
            return "Inside a package, skipped: \((path as NSString).lastPathComponent)"
        case .nonReclaimable(let path):
            return "iCloud placeholder (frees little): \((path as NSString).lastPathComponent)"
        }
    }
}
