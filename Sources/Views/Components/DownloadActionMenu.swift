import SwiftUI

struct DownloadActionMenu: View {
    let item: MediaItem
    let store: AppStore
    let onDownload: () -> Void
    let onPlayOffline: (OfflineDownload) -> Void
    let onClear: (OfflineDownload) -> Void

    @Environment(GameBoyTheme.self) private var theme

    var body: some View {
        Menu {
            actions
        } label: {
            Text("...")
                .font(.pixel(.headline))
                .foregroundStyle(theme.secondaryInk)
                .frame(width: 44, height: 44)
                .background(theme.panel)
                .overlay { PixelFrame() }
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .accessibilityLabel("More options for \(item.name)")
        .accessibilityValue(accessibilityValue)
        .accessibilityIdentifier("download.actions.\(item.id)")
    }

    @ViewBuilder
    private var actions: some View {
        if let phase = store.downloads.phase(for: item.id) {
            switch phase {
            case .preparing, .downloading:
                Button("CANCEL DOWNLOAD") {
                    store.downloads.cancel(itemID: item.id)
                }
            case .failed:
                Button("TRY DOWNLOAD AGAIN...") { onDownload() }
            }
        } else if let download = store.downloads.record(for: item.id) {
            Button("PLAY OFFLINE") { onPlayOffline(download) }
            Button("REPLACE DOWNLOAD...") { onDownload() }
            Button("CLEAR DOWNLOAD", role: .destructive) { onClear(download) }
        } else {
            Button("DOWNLOAD...") { onDownload() }
        }
    }

    private var accessibilityValue: String {
        if let phase = store.downloads.phase(for: item.id) {
            return phase.accessibilityTitle
        }
        return store.downloads.record(for: item.id) == nil ? "NOT DOWNLOADED" : "DOWNLOADED"
    }
}
