import SwiftUI

struct LiveTVChannelRow: View {
    let channel: MediaItem
    let store: AppStore
    let date: Date

    @Environment(GameBoyTheme.self) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink {
                MediaDetailView(item: channel, store: store)
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        PosterImage(item: channel, request: store.imageRequest(for: channel, maxWidth: 160))
                            .frame(width: 56, height: 56)
                            .clipped()
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(channel.name.uppercased())
                                .font(.pixel(.callout))
                            if let number = channel.number {
                                Text("CHANNEL \(number)")
                                    .font(.pixel(.caption2))
                                    .foregroundStyle(theme.accent)
                            }
                        }
                    }
                    if let program = channel.currentProgram, program.isAiring(at: date) {
                        Text("NOW // \(program.name.uppercased())")
                            .font(.pixel(.caption))
                        if let start = program.start, let end = program.end {
                            Text(
                                "\(start.formatted(date: .omitted, time: .shortened)) - "
                                    + end.formatted(date: .omitted, time: .shortened)
                            )
                            .font(.pixel(.caption2))
                            .foregroundStyle(theme.accent)
                        }
                        PixelProgressBar(value: program.progress(at: date))
                            .accessibilityHidden(true)
                    } else {
                        Text("NO CURRENT PROGRAM INFO")
                            .font(.pixel(.caption2))
                            .foregroundStyle(theme.accent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Open channel and TV guide")
            FavoriteButton(item: channel, store: store)
        }
        .foregroundStyle(theme.ink)
        .pixelPanel(padding: 12)
    }
}
