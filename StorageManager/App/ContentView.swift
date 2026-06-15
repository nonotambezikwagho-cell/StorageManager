import SwiftUI

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        Group {
            if model.fdaGranted {
                mainSplit
            } else {
                OnboardingView()
            }
        }
        .environmentObject(model)
        .overlay(alignment: .bottom) { toast }
        .sheet(item: $model.pending) { pending in
            DeleteConfirmationView(pending: pending)
                .environmentObject(model)
        }
        .onAppear {
            model.refreshVolume()
            model.refreshTrash()
        }
        .animation(.default, value: model.toast)
    }

    private var mainSplit: some View {
        NavigationSplitView {
            List(selection: $model.section) {
                Label("Browse", systemImage: "internaldrive").tag(AppModel.Section.browse)
                Label("Clean Junk", systemImage: "sparkles").tag(AppModel.Section.junk)
                Label("Trash", systemImage: "trash").tag(AppModel.Section.trash)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            switch model.section {
            case .browse: BrowseView()
            case .junk: JunkCleanupView()
            case .trash: TrashReclaimView()
            }
        }
    }

    @ViewBuilder private var toast: some View {
        if let message = model.toast {
            Text(message)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .shadow(radius: 6, y: 2)
                .padding(.bottom, 16)
                .task(id: message) {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    model.toast = nil
                }
        }
    }
}

#Preview {
    ContentView()
}
