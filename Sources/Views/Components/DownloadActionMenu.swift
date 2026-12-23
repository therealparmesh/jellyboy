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
                .foregroundStyle(theme.accent)
                .frame(width: 50, height: 50)
                .background(theme.panel)
                .overlay { PixelFrame() }
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        #if os(macOS)
            .menuStyle(.borderlessButton)
        #endif
        .accessibilityLabel("More options for \(item.name)")
        .accessibilityValue(accessibilityValue)
        .accessibilityIdentifier("download.actions.\(item.id)")
    }

    @ViewBuilder
    private var actions: some View {
        let download = store.downloads.record(for: item.id)
        if let download {
            Button("PLAY OFFLINE") { onPlayOffline(download) }
        }
        if let phase = store.downloads.phase(for: item.id) {
            switch phase {
            case .preparing, .downloading:
                Button("CANCEL DOWNLOAD") {
                    store.downloads.cancel(itemID: item.id)
                }
            case .failed:
                Button("TRY DOWNLOAD AGAIN...") { onDownload() }
                Button("DISMISS ERROR") { store.downloads.cancel(itemID: item.id) }
            }
        } else {
            Button(download == nil ? "DOWNLOAD..." : "REPLACE DOWNLOAD...") {
                onDownload()
            }
        }
        if let download {
            Button("CLEAR DOWNLOAD", role: .destructive) { onClear(download) }
        }
    }

    private var accessibilityValue: String {
        if let phase = store.downloads.phase(for: item.id) {
            return phase.accessibilityTitle
        }
        return store.downloads.record(for: item.id) == nil ? "NOT DOWNLOADED" : "DOWNLOADED"
    }
}
