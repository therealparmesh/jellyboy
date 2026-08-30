import SwiftUI

struct EpisodeListView: View {
    private enum EpisodeLoadState {
        case idle
        case loading
        case loaded(episodes: [MediaItem], nextUp: MediaItem?)
        case failed(String)
    }

    let series: MediaItem
    let store: AppStore
    let onPlay: (MediaItem, OfflineDownload?) -> Void
    let onDownload: (MediaItem) -> Void
    let onClearDownload: (OfflineDownload) -> Void

    @Environment(GameBoyTheme.self) private var theme
    @State private var state: EpisodeLoadState = .idle

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("EPISODES")
                .font(.pixel(.headline))
                .foregroundStyle(theme.ink)

            content
        }
        .task(id: "\(series.id)-\(store.playbackRevision)") { await loadEpisodes() }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle, .loading:
            HStack(spacing: 10) {
                Text("...")
                Text("LOADING EPISODES...")
            }
            .font(.pixel(.caption))
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pixelPanel()

        case .failed(let message):
            VStack(spacing: 12) {
                Text(message)
                Button("TRY AGAIN") {
                    Task { await loadEpisodes() }
                }
                .buttonStyle(PixelButtonStyle(fillsWidth: false))
            }
            .font(.pixel(.caption))
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity)
            .pixelPanel()

        case .loaded(let episodes, let nextUp):
            if episodes.isEmpty {
                Text("NO EPISODES FOUND.")
                    .font(.pixel(.caption))
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity)
                    .pixelPanel()
            } else {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let nextUp {
                        Text("NEXT UP")
                            .font(.pixel(.headline))
                            .foregroundStyle(theme.ink)
                        episodeEntry(nextUp)
                        Text("ALL EPISODES")
                            .font(.pixel(.headline))
                            .foregroundStyle(theme.ink)
                            .padding(.top, 2)
                    }
                    ForEach(episodes) { episode in
                        episodeEntry(episode)
                    }
                }
            }
        }
    }

    private func episodeEntry(_ episode: MediaItem) -> some View {
        HStack(spacing: 8) {
            Button {
                onPlay(episode, nil)
            } label: {
                EpisodeRow(episode: episode)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            if !store.isDemo {
                DownloadActionMenu(
                    item: episode,
                    store: store,
                    onDownload: { onDownload(episode) },
                    onPlayOffline: { onPlay(episode, $0) },
                    onClear: onClearDownload
                )
            }
        }
    }

    private func loadEpisodes() async {
        state = .loading
        do {
            async let episodesRequest = store.episodes(for: series)
            async let nextUpRequest = try? store.nextUp(for: series)
            let episodes = try await episodesRequest
            let nextUp = await nextUpRequest
            guard !Task.isCancelled else { return }
            state = .loaded(episodes: episodes, nextUp: nextUp)
        } catch is CancellationError {
            return
        } catch {
            state = .failed(
                (error as? LocalizedError)?.errorDescription ?? "EPISODES COULDN'T LOAD."
            )
        }
    }
}

private struct EpisodeRow: View {
    @Environment(GameBoyTheme.self) private var theme
    let episode: MediaItem

    var body: some View {
        HStack(spacing: 8) {
            PixelCursor(isVisible: true)
            VStack(alignment: .leading, spacing: 7) {
                Text([episode.episodeCode, episode.name.uppercased()].compactMap { $0 }.joined(separator: " // "))
                    .font(.pixel(.callout))
                    .lineLimit(2)
                if let duration = episode.durationText {
                    Text(duration)
                        .font(.pixel(.caption2))
                        .foregroundStyle(theme.secondaryInk)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(episode.resumeTicks > 0 ? "RESUME" : "PLAY")
                .font(.pixel(.caption2))
                .foregroundStyle(theme.paper)
                .padding(.horizontal, 8)
                .frame(minHeight: 34)
                .background(theme.accent)
                .overlay { PixelFrame() }
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(theme.ink)
        .pixelPanel(padding: 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [episode.episodeCode, episode.name, episode.resumeTicks > 0 ? "RESUME" : "PLAY"]
            .compactMap { $0 }
        if let ticks = episode.runTimeTicks {
            let minutes = max(Int(Double(ticks) / 10_000_000 / 60), 1)
            parts.insert("\(minutes) MINUTES", at: max(parts.count - 1, 0))
        }
        return parts.joined(separator: ", ")
    }
}
