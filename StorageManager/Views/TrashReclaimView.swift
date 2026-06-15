import SwiftUI

/// U8 UI — the only place space is actually reclaimed. Emptying is permanent, so
/// it sits behind an explicit, separate destructive confirmation.
struct TrashReclaimView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            banner
            Divider()
            content
            Divider()
            footer
        }
        .navigationTitle("Trash")
        .onAppear { model.refreshTrash() }
        .alert("Permanently remove \(model.trashSelection.count) item(s)?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) { }
            Button("Permanently Remove", role: .destructive) { model.emptySelectedTrash() }
        } message: {
            Text("This frees \(ByteFormatting.string(model.trashSelectedSize)) and cannot be undone.")
        }
    }

    private var banner: some View {
        HStack {
            Image(systemName: "trash")
            Text("Items here are recoverable until you remove them. Emptying is the only way to actually free space.")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(10)
    }

    @ViewBuilder private var content: some View {
        if model.trashEntries.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "trash.slash").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("Trash is empty").font(.title3.weight(.semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(model.trashEntries) { entry in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { model.trashSelection.contains(entry.path) },
                            set: { on in
                                if on { model.trashSelection.insert(entry.path) }
                                else { model.trashSelection.remove(entry.path) }
                            }
                        ))
                        .labelsHidden()
                        Text(entry.name).lineLimit(1)
                        Spacer()
                        Text(ByteFormatting.string(entry.size))
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private var footer: some View {
        HStack {
            Button("Select All") {
                model.trashSelection = Set(model.trashEntries.map(\.path))
            }
            .disabled(model.trashEntries.isEmpty)
            Spacer()
            Text("\(ByteFormatting.string(model.trashSelectedSize)) selected")
                .foregroundStyle(.secondary)
            Button(role: .destructive) {
                confirming = true
            } label: {
                Label("Reclaim (Permanent)", systemImage: "bolt.fill")
            }
            .disabled(model.trashSelection.isEmpty)
        }
        .padding(10)
    }
}
