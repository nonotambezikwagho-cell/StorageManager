import SwiftUI

/// U6 — review tiered junk by category and stage it via the safe-delete flow,
/// with an honest "pending in Trash" total.
struct JunkCleanupView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            content
            Divider()
            footer
        }
        .navigationTitle("Clean Junk")
        .task {
            if model.junkCategories.isEmpty { await model.scanJunk() }
        }
    }

    @ViewBuilder private var content: some View {
        if model.isScanningJunk {
            ProgressView("Looking for junk…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.junkCategories.allSatisfy(\.items.isEmpty) {
            VStack(spacing: 12) {
                Image(systemName: "sparkles").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("Nothing obvious to clean").font(.title3.weight(.semibold))
                Text("No junk found in the safe categories.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(model.junkCategories) { category in
                    JunkCategoryRow(category: category)
                }
                Section {
                    Toggle("Also look at old downloads (riskier — off by default)",
                           isOn: Binding(
                            get: { model.includeHeuristicJunk },
                            set: { model.includeHeuristicJunk = $0; Task { await model.scanJunk() } }
                           ))
                }
            }
            .listStyle(.inset)
        }
    }

    private var footer: some View {
        HStack {
            Text("Pending in Trash: \(ByteFormatting.string(model.junkPendingTotal))")
                .foregroundStyle(.secondary)
            Spacer()
            Button(role: .destructive) {
                model.requestJunkCleanup()
            } label: {
                Label("Clean", systemImage: "trash")
            }
            .disabled(model.junkPendingTotal == 0)
        }
        .padding(10)
    }
}

private struct JunkCategoryRow: View {
    @EnvironmentObject private var model: AppModel
    let category: JunkCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("", isOn: Binding(
                    get: { model.enabledJunkIDs.contains(category.id) },
                    set: { on in
                        if on { model.enabledJunkIDs.insert(category.id) }
                        else { model.enabledJunkIDs.remove(category.id) }
                    }
                ))
                .labelsHidden()
                Text(category.title).font(.body.weight(.medium))
                tierBadge
                Spacer()
                Text(ByteFormatting.string(category.totalSize))
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            Text(category.disclosure)
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var tierBadge: some View {
        let (label, color): (String, Color) = {
            switch category.tier {
            case .buildOutput: return ("safe", .green)
            case .regenerableWithCost: return ("has a cost", .yellow)
            case .heuristic: return ("review", .orange)
            }
        }()
        return Text(label)
            .font(.caption2)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.18), in: Capsule())
    }
}
