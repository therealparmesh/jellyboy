import SwiftUI

struct AppRootView: View {
    let store: AppStore

    var body: some View {
        ZStack {
            if ProcessInfo.processInfo.arguments.contains("--demo-player"),
                let sample = MediaItem.sampleLibrary.first
            {
                PlayerView(item: sample, store: store)
            } else if store.isConnected {
                LibraryView(store: store)
                    .id(store.session?.id)
            } else {
                ConnectView(store: store)
            }
        }
        .lineSpacing(4)
        .preferredColorScheme(.light)
    }
}

#Preview("Library — Red") {
    AppRootView(store: .previewLibrary())
        .environment(GameBoyTheme(gameVersion: .red, persistsChanges: false))
        .frame(minWidth: 390, minHeight: 720)
}

#Preview("Connect — Blue") {
    AppRootView(store: .previewSignedOut())
        .environment(GameBoyTheme(gameVersion: .blue, persistsChanges: false))
        .frame(minWidth: 390, minHeight: 720)
}
