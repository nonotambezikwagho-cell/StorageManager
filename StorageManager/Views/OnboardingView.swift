import SwiftUI

/// U7 — Full Disk Access gate. Honest about the relaunch requirement and never a
/// dead end (the user can recheck or quit-and-reopen).
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield")
                .font(.system(size: 52)).foregroundStyle(.tint)
            Text("Grant Full Disk Access")
                .font(.title.weight(.semibold))
            Text("StorageManager needs Full Disk Access to see everything that fills your disk — caches, app data, and large files in your Library. Without it, most of your storage is invisible.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)

            VStack(alignment: .leading, spacing: 8) {
                step(1, "Open Privacy & Security settings.")
                step(2, "Turn on StorageManager in the Full Disk Access list (add it with “+” if needed).")
                step(3, "Quit and reopen — the grant only takes effect after a relaunch.")
            }
            .frame(maxWidth: 460, alignment: .leading)

            HStack(spacing: 12) {
                Button {
                    FullDiskAccess.openSettingsPane()
                } label: {
                    Label("Open Settings", systemImage: "gearshape")
                }
                .buttonStyle(.borderedProminent)

                Button("I've granted it — Quit & Reopen") {
                    FullDiskAccess.relaunch()
                }

                Button("Re-check") { model.recheckFDA() }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n)")
                .font(.caption.weight(.bold))
                .frame(width: 20, height: 20)
                .background(.tint, in: Circle())
                .foregroundStyle(.white)
            Text(text)
        }
    }
}
