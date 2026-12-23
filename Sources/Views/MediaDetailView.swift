import SwiftUI

struct MediaDetailView: View {
    let item: MediaItem
    let store: AppStore
    var offlineDownload: OfflineDownload? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(GameBoyTheme.self) private var theme
    @State private var playbackSelection: PlaybackSelection?
    @State private var downloadItem: MediaItem?
    @State private var downloadToClear: OfflineDownload?

    var body: some View {
        ZStack {
            theme.screen.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    #if os(iOS)
                        detailHeader
                    #endif
                    if currentItem.isLiveChannel {
                        facts
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 24) {
                                poster
                                    .frame(width: 220)
                                facts
                                    .frame(minWidth: 320, idealWidth: 320, maxWidth: .infinity, alignment: .leading)
                            }

                            VStack(alignment: .leading, spacing: 18) {
                                poster
                                    .frame(maxWidth: 240)
                                    .frame(maxWidth: .infinity)
                                facts
                            }
                        }
                    }

                    if currentItem.isSeries {
                        EpisodeListView(
                            series: currentItem,
                            store: store,
                            onPlay: { playbackSelection = PlaybackSelection(item: $0, offlineDownload: $1) },
                            onDownload: { downloadItem = $0 },
                            onClearDownload: { downloadToClear = $0 }
                        )
                    } else if currentItem.isLiveChannel {
                        LiveTVGuideView(channel: currentItem, store: store)
                    }
                }
                .padding(18)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(currentItem.name.uppercased())
        #if os(iOS)
            .navigationBarBackButtonHidden(true)
            .toolbar(.hidden, for: .navigationBar)
        #endif
        #if os(iOS)
            .fullScreenCover(item: $playbackSelection) { selection in
                PlayerView(
                    item: selection.item,
                    store: store,
                    offlineDownload: selection.offlineDownload
                )
                .environment(theme)
            }
        #elseif os(macOS)
            .sheet(item: $playbackSelection) { selection in
                PlayerView(
                    item: selection.item,
                    store: store,
                    offlineDownload: selection.offlineDownload
                )
                .environment(theme)
                .frame(minWidth: 820, minHeight: 520)
            }
        #endif
        #if os(iOS)
            .fullScreenCover(item: $downloadItem) { selected in
                DownloadOptionsView(item: selected, store: store)
                .environment(theme)
            }
        #else
            .sheet(item: $downloadItem) { selected in
                DownloadOptionsView(item: selected, store: store)
                .environment(theme)
                .frame(minWidth: 520, minHeight: 620)
            }
        #endif
        .overlay {
            if let downloadToClear {
                PixelConfirmationDialog(
                    title: "CLEAR THIS DOWNLOAD?",
                    message: "REMOVE THE DOWNLOAD FROM THIS DEVICE. THE SERVER COPY STAYS SAFE.",
                    actionTitle: "CLEAR",
                    onConfirm: {
                        store.downloads.remove(downloadToClear)
                        if isPresentingOffline { dismiss() }
                    },
                    onDismiss: { self.downloadToClear = nil }
                )
            }
        }
    }

    #if os(iOS)
        private var detailHeader: some View {
            HStack(spacing: 10) {
                Button("BACK") { dismiss() }
                    .buttonStyle(PixelCompactButtonStyle())
                    .accessibilityIdentifier("detail.back")
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentItem.name.uppercased())
                        .font(.pixel(.callout))
                        .lineLimit(1)
                    Text(currentItem.mediaKind)
                        .font(.pixel(.caption2))
                        .foregroundStyle(theme.accent)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(theme.ink)
            .pixelPanel(padding: 10)
        }
    #endif

    private var poster: some View {
        PosterImage(
            item: currentItem,
            request: isPresentingOffline ? nil : store.imageRequest(for: currentItem, maxWidth: 700),
            localURL: isPresentingOffline ? localRecord.flatMap(store.downloads.posterURL) : nil
        )
        .aspectRatio(2 / 3, contentMode: .fit)
        .overlay { PixelFrame() }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(currentItem.name.uppercased())
                    .font(.pixel(.title))
                    .foregroundStyle(theme.ink)

                Text(metadataLine)
                    .font(.pixel(.caption))
                    .foregroundStyle(theme.accent)
            }

            if !currentItem.isSeries {
                HStack(spacing: 8) {
                    Button {
                        play(isPresentingOffline ? localRecord : nil)
                    } label: {
                        HStack {
                            PixelCursor(isVisible: true)
                            Text(playButtonTitle)
                        }
                    }
                    .buttonStyle(PixelButtonStyle())
                    .disabled(isPresentingOffline && localRecord == nil)

                    if !isPresentingOffline {
                        FavoriteButton(item: currentItem, store: store)
                    }

                    if !store.isDemo, !currentItem.isLiveChannel {
                        DownloadActionMenu(
                            item: currentItem,
                            store: store,
                            onDownload: { downloadItem = currentItem },
                            onPlayOffline: { play($0) },
                            onClear: { downloadToClear = $0 }
                        )
                    }
                }

                downloadStatus
            } else {
                FavoriteButton(item: currentItem, store: store, showsTitle: true)
            }

            if !currentItem.isLiveChannel {
                VStack(alignment: .leading, spacing: 10) {
                    Text("ABOUT")
                        .font(.pixel(.caption))
                    Text(
                        (currentItem.overview?.isEmpty == false ? currentItem.overview : nil)
                            ?? "NO DESCRIPTION AVAILABLE."
                    )
                    .font(.pixel(.callout))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(theme.ink)
                .pixelPanel()
            }
        }
    }

    private var metadataLine: String {
        var parts = [currentItem.mediaKind]
        if let year = currentItem.productionYear { parts.append(String(year)) }
        if let duration = currentItem.durationText { parts.append(duration) }
        if let rating = currentItem.communityRating { parts.append(String(format: "R %.1f", rating)) }
        return parts.joined(separator: " // ")
    }

    private var playButtonTitle: String {
        if isPresentingOffline { return "PLAY OFFLINE" }
        if currentItem.resumeTicks > 0 { return "RESUME" }
        if currentItem.isAudio { return "LISTEN" }
        if currentItem.isLiveChannel { return "WATCH LIVE" }
        return "WATCH"
    }

    @ViewBuilder
    private var downloadStatus: some View {
        if let phase = store.downloads.phase(for: item.id) {
            Text(phase.title)
                .font(.pixel(.caption2))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .pixelPanel(padding: 10)
        } else if let localRecord {
            Text(offlineSummary(for: localRecord))
                .font(.pixel(.caption2))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .pixelPanel(padding: 10)
        } else if isPresentingOffline {
            Text("THIS DOWNLOAD WAS CLEARED.")
                .font(.pixel(.caption2))
                .foregroundStyle(theme.ink)
        }
    }

    private var localRecord: OfflineDownload? {
        store.downloads.record(for: item.id)
    }

    private var isPresentingOffline: Bool {
        offlineDownload != nil
    }

    private func play(_ offlineDownload: OfflineDownload?) {
        playbackSelection = PlaybackSelection(item: currentItem, offlineDownload: offlineDownload)
    }

    private func offlineSummary(for download: OfflineDownload) -> String {
        "QUALITY \(download.quality.title) // AUDIO \(download.audioTitle) // "
            + "SUBTITLES \(download.subtitleTitle) // \(download.sizeText)"
    }

    private var currentItem: MediaItem {
        isPresentingOffline ? localRecord?.item ?? item : store.currentItem(for: item)
    }

}

private struct PlaybackSelection: Identifiable {
    let id = UUID()
    let item: MediaItem
    var offlineDownload: OfflineDownload? = nil
}
