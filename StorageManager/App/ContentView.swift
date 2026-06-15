import SwiftUI

/// Placeholder shell. Replaced by the real sidebar navigation in U3/U6/U7.
struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "internaldrive")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("StorageManager")
                .font(.title2.weight(.semibold))
            Text("Engine wired up. UI coming next.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    ContentView()
}
