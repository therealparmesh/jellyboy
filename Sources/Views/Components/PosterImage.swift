import SwiftUI

#if os(iOS)
    import UIKit
    private typealias PlatformImage = UIImage
#elseif os(macOS)
    import AppKit
    private typealias PlatformImage = NSImage
#endif

struct PosterImage: View {
    let item: MediaItem
    let request: URLRequest?
    var localURL: URL? = nil

    @Environment(GameBoyTheme.self) private var theme
    @State private var loadedImage: PlatformImage?
    @State private var didFail = false

    var body: some View {
        Color.clear
            .overlay {
                if let loadedImage {
                    let image = swiftUIImage(from: loadedImage)
                    if item.isLiveChannel {
                        ZStack {
                            theme.panel
                            image
                                .resizable()
                                .interpolation(.none)
                                .scaledToFit()
                                .padding(12)
                                .saturation(0.42)
                                .contrast(1.18)
                        }
                    } else {
                        image
                            .resizable()
                            .interpolation(.none)
                            .scaledToFill()
                            .saturation(0.42)
                            .contrast(1.18)
                    }
                } else {
                    PixelPoster(
                        item: item,
                        isLoading: loadedImage == nil && localURL == nil && request != nil && !didFail
                    )
                }
            }
            .clipped()
            .task(id: localURL ?? request?.url) {
                loadedImage = nil
                didFail = false
                do {
                    let decoded: PlatformImage?
                    if let localURL {
                        decoded = try await Task.detached(priority: .utility) {
                            let data = try Data(contentsOf: localURL, options: .mappedIfSafe)
                            return Self.decodeImage(from: data)
                        }.value
                    } else if let request {
                        let (downloaded, response) = try await URLSession.shared.data(for: request)
                        guard let response = response as? HTTPURLResponse,
                            (200..<300).contains(response.statusCode)
                        else {
                            throw URLError(.badServerResponse)
                        }
                        guard !downloaded.isEmpty else { throw URLError(.zeroByteResource) }
                        decoded = await Task.detached(priority: .utility) {
                            Self.decodeImage(from: downloaded)
                        }.value
                    } else {
                        return
                    }
                    try Task.checkCancellation()
                    if let decoded {
                        loadedImage = decoded
                    } else {
                        didFail = true
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    didFail = true
                }
            }
            .accessibilityLabel("Poster for \(item.name)")
    }

    private static func decodeImage(from data: Data) -> PlatformImage? {
        #if os(iOS)
            UIImage(data: data)
        #elseif os(macOS)
            NSImage(data: data)
        #endif
    }

    private func swiftUIImage(from platformImage: PlatformImage) -> Image {
        #if os(iOS)
            Image(uiImage: platformImage)
        #elseif os(macOS)
            Image(nsImage: platformImage)
        #endif
    }
}

private struct PixelPoster: View {
    @Environment(GameBoyTheme.self) private var theme
    let item: MediaItem
    let isLoading: Bool

    private var seed: Int {
        item.name.unicodeScalars.reduce(17) { ($0 &* 31 &+ Int($1.value)) & 0x7FFF }
    }

    var body: some View {
        GeometryReader { proxy in
            let columns = 8
            let rows = 12
            let unit = max(proxy.size.width / CGFloat(columns), 1)

            ZStack {
                theme.accent

                Canvas { context, _ in
                    for row in 0..<rows {
                        for column in 0..<columns {
                            let value = (seed &+ row * 19 &+ column * 37 &+ row * column * 7) % 11
                            guard value < 4 else { continue }
                            let rect = CGRect(
                                x: CGFloat(column) * unit,
                                y: CGFloat(row) * unit,
                                width: ceil(unit),
                                height: ceil(unit)
                            )
                            context.fill(
                                Path(rect),
                                with: .color(value == 0 ? theme.ink : theme.screen)
                            )
                        }
                    }
                }

                VStack(spacing: 6) {
                    Text(monogram)
                        .font(.pixel(.title))
                        .foregroundStyle(theme.panel)

                    if isLoading {
                        Text("...")
                            .font(.pixel(.caption))
                            .foregroundStyle(theme.panel)
                            .accessibilityLabel("Loading image")
                    }
                }
                .padding(8)
                .background(theme.accent)
                .overlay { Rectangle().stroke(theme.ink, lineWidth: 3) }
            }
        }
    }

    private var monogram: String {
        item.name
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
            .uppercased()
    }
}
