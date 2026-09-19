import SwiftUI

struct FavoriteButton: View {
    let item: MediaItem
    let store: AppStore
    var showsTitle = false

    @Environment(GameBoyTheme.self) private var theme
    @State private var errorMessage: String?

    var body: some View {
        Button {
            Task {
                do {
                    try await store.setFavorite(!store.isFavorite(item), for: item)
                } catch is CancellationError {
                    return
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: store.isFavorite(item) ? "heart.fill" : "heart")
                    .font(.system(size: 18, weight: .semibold))
                if showsTitle {
                    Text(store.isFavorite(item) ? "FAVORITE" : "ADD TO FAVORITES")
                        .font(.pixel(.caption))
                }
            }
            .foregroundStyle(theme.accent)
            .padding(.horizontal, showsTitle ? 12 : 0)
            .frame(minWidth: 50, minHeight: 50)
            .background(theme.panel)
            .overlay { PixelFrame() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.favoriteRequests.contains(item.id))
        .opacity(store.favoriteRequests.contains(item.id) ? theme.disabledControlOpacity : 1)
        .accessibilityLabel("\(store.isFavorite(item) ? "Remove favorite" : "Add favorite"): \(item.name)")
        .accessibilityValue(store.favoriteRequests.contains(item.id) ? "Saving" : "")
        .accessibilityIdentifier("favorite.\(item.id)")
        .alert(
            "COULDN'T UPDATE FAVORITE",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "PLEASE TRY AGAIN.")
        }
    }
}
