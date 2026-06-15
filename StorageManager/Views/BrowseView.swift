import SwiftUI

/// U3 — storage browser: largest-first drill-down with size bars, checkbox
/// multi-select, honest volume accounting, and a route into the safe-delete flow.
struct BrowseView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            VolumeHeaderView()
            Divider()
            content
            Divider()
            footer
        }
        .navigationTitle("Browse")
    }

    @ViewBuilder private var content: some View {
        if model.isScanning {
            VStack(spacing: 10) {
                ProgressView()
                Text(model.scanStatus).foregroundStyle(.secondary)
                Button("Cancel") { } // cancellation hook reserved for a future iteration
                    .hidden()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let root = model.rootNode, let children = root.children, !children.isEmpty {
            List {
                OutlineGroup(children, children: \.children) { node in
                    BrowseRow(node: node)
                }
            }
            .listStyle(.inset)
        } else {
            emptyState
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass.circle")
                .font(.system(size: 44)).foregroundStyle(.secondary)
            Text("See what's using your disk")
                .font(.title3.weight(.semibold))
            Text("Scan your Home folder to find the biggest files and folders.")
                .foregroundStyle(.secondary)
            Button {
                Task { await model.scanHome() }
            } label: {
                Label("Scan Home Folder", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var footer: some View {
        HStack {
            Button {
                Task { await model.scanHome() }
            } label: {
                Label("Rescan", systemImage: "arrow.clockwise")
            }
            Spacer()
            Text("\(model.browseSelection.count) selected")
                .foregroundStyle(.secondary)
            Button(role: .destructive) {
                model.requestBrowseDeletion()
            } label: {
                Label("Move to Trash", systemImage: "trash")
            }
            .disabled(model.browseSelection.isEmpty)
        }
        .padding(10)
    }
}

private struct BrowseRow: View {
    @EnvironmentObject private var model: AppModel
    let node: FileNode

    var body: some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { model.browseSelection.contains(node.path) },
                set: { isOn in
                    if isOn { model.browseSelection.insert(node.path) }
                    else { model.browseSelection.remove(node.path) }
                }
            ))
            .labelsHidden()

            Image(systemName: node.readError ? "lock.fill" : (node.isDirectory ? "folder.fill" : "doc"))
                .foregroundStyle(node.readError ? .orange : .secondary)
            Text(node.name).lineLimit(1)
            if node.isOffloaded {
                Text("iCloud").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.blue.opacity(0.15), in: Capsule())
            }
            if node.readError {
                Text("no access").font(.caption2).foregroundStyle(.orange)
            }
            Spacer()
            Text(ByteFormatting.string(node.allocatedSize))
                .foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

/// Volume summary with honest purgeable + Trash accounting (KTD6/R8/R10).
struct VolumeHeaderView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let v = model.volume {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("This Mac").font(.headline)
                    Spacer()
                    Text("\(ByteFormatting.string(v.available)) free of \(ByteFormatting.string(v.capacity))")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 14) {
                    accounting("Purgeable", v.purgeable,
                               note: "Reclaimed by macOS automatically — deleting files won't free it.")
                    if v.trashSize > 0 {
                        Button {
                            model.section = .trash
                        } label: {
                            accounting("In Trash", v.trashSize, note: "Empty Trash to actually reclaim.")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(10)
        }
    }

    private func accounting(_ label: String, _ bytes: Int64, note: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(label): \(ByteFormatting.string(bytes))").font(.subheadline)
            Text(note).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
