import SwiftUI

struct LibraryHeader: View {
    let store: AppStore
    let isOffline: Bool
    let onClear: () -> Void
    let onRefresh: () async -> Void

    @Environment(GameBoyTheme.self) private var theme
    #if os(iOS)
        @State private var showsSettings = false
    #endif

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 4)
                actions.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 12) {
                title
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(theme.ink)
        .pixelPanel(padding: 10)
        #if os(iOS)
            .fullScreenCover(isPresented: $showsSettings) {
                SettingsView(store: store)
                .environment(theme)
            }
        #endif
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("jellyboy")
                .font(.pixel(.headline))
            Text("TINY JELLYFIN PLAYER")
                .font(.pixel(.caption2))
                .foregroundStyle(theme.accent)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if isOffline {
                Button("CLEAR", action: onClear)
                    .buttonStyle(PixelCompactButtonStyle())
                    .disabled(store.downloads.records.isEmpty && store.downloads.phases.isEmpty)
                    .accessibilityLabel("Clear all downloads")
            } else {
                Button("REFRESH") { Task { await onRefresh() } }
                    .buttonStyle(PixelCompactButtonStyle())
                    .accessibilityLabel("Refresh current library")
            }

            #if os(macOS)
                SettingsLink { Text("SETTINGS") }
                    .buttonStyle(PixelCompactButtonStyle())
            #else
                Button("SETTINGS") { showsSettings = true }
                    .buttonStyle(PixelCompactButtonStyle())
                    .accessibilityLabel("Settings")
            #endif
        }
    }
}
