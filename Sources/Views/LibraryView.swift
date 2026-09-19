import SwiftUI

struct LibraryView: View {
    private static let libraryPrefix = "library:"
    private static let liveTVShelfID = "utility:live-tv"
    private static let offlineShelfID = "utility:offline"

    let store: AppStore

    @Environment(GameBoyTheme.self) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var query = ""
    @State private var showsClearAllConfirmation = false
    @State private var showsShelfMenu = false
    @State private var selectedShelfID: String?
    @State private var favoritesOnly = false

    private let contentWidth: CGFloat = 1_100
    private let columns = [
        GridItem(.adaptive(minimum: 132, maximum: 196), spacing: 14, alignment: .top)
    ]

    private var selectedLibrary: MediaLibrary? {
        guard let selectedShelfID, selectedShelfID.hasPrefix(Self.libraryPrefix) else { return nil }
        let libraryID = String(selectedShelfID.dropFirst(Self.libraryPrefix.count))
        return store.libraries.first { $0.id == libraryID }
    }

    private var shelfTitle: String {
        if let selectedLibrary { return selectedLibrary.name.uppercased() }
        switch selectedShelfID {
        case Self.liveTVShelfID: return "LIVE TV"
        case Self.offlineShelfID: return "OFFLINE"
        default: return "LIBRARIES"
        }
    }

    private var shelfOptions: [PixelMenuOption] {
        store.libraries.map { library in
            let id = Self.libraryPrefix + library.id
            return PixelMenuOption(
                id: id,
                title: library.name,
                isSelected: selectedShelfID == id
            )
        } + [
            PixelMenuOption(
                id: Self.liveTVShelfID,
                title: "LIVE TV",
                isSelected: selectedShelfID == Self.liveTVShelfID
            ),
            PixelMenuOption(
                id: Self.offlineShelfID,
                title: "OFFLINE",
                isSelected: selectedShelfID == Self.offlineShelfID
            ),
        ]
    }

    private var shelfItems: [MediaItem] {
        if let selectedLibrary { return store.items(in: selectedLibrary) }
        switch selectedShelfID {
        case Self.liveTVShelfID: return store.liveTVChannels
        case Self.offlineShelfID: return store.downloads.listedItems
        default: return []
        }
    }

    private var visibleItems: [MediaItem] {
        let search = searchQuery
        let items = shelfItems.filter { item in
            (!favoritesOnly || store.isFavorite(item))
                && (search.isEmpty || item.name.localizedCaseInsensitiveContains(search)
                    || (item.isLiveChannel
                        && (item.currentProgram?.name.localizedCaseInsensitiveContains(search) == true
                            || item.number?.localizedCaseInsensitiveContains(search) == true)))
        }
        guard selectedShelfID == Self.liveTVShelfID else { return items }
        return items.filter { store.isFavorite($0) } + items.filter { !store.isFavorite($0) }
    }

    private var searchQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var activeState: AppStore.LibraryState {
        if let selectedLibrary { return store.state(for: selectedLibrary) }
        switch selectedShelfID {
        case Self.liveTVShelfID: return store.liveTVState
        case Self.offlineShelfID: return .loaded
        default: return store.libraryState
        }
    }

    var body: some View {
        let items = visibleItems
        return NavigationStack {
            ZStack {
                theme.screen.ignoresSafeArea()

                VStack(spacing: 0) {
                    LibraryHeader(
                        store: store,
                        isOffline: selectedShelfID == Self.offlineShelfID,
                        onClear: { showsClearAllConfirmation = true },
                        onRefresh: { await reloadShelf(force: true) }
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16)
                    .padding(.bottom, 14)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            statusPanel(itemCount: items.count)
                            if selectedLibrary != nil || selectedShelfID == Self.liveTVShelfID {
                                Toggle("FAVORITES ONLY", isOn: $favoritesOnly)
                                    .font(.pixel(.caption))
                                    .tint(theme.accent)
                                    .foregroundStyle(theme.ink)
                                    .pixelPanel(padding: 12)
                                    .accessibilityIdentifier("library.favorites")
                            }
                            if case .failed(let message) = activeState, !items.isEmpty {
                                PixelStateView(title: "REFRESH FAILED", detail: message, actionTitle: "TRY AGAIN") {
                                    Task { await reloadShelf(force: true) }
                                }
                            }
                            libraryContent(items: items)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 18)
                    }
                    .refreshable {
                        await reloadShelf(force: true)
                    }

                    PixelSearchField(
                        text: $query,
                        prompt: selectedShelfID == Self.liveTVShelfID
                            ? "SEARCH CHANNELS OR PROGRAMS" : "SEARCH THIS LIBRARY"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 12)
                }
                .frame(maxWidth: contentWidth)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)

                if showsShelfMenu {
                    PixelChoiceMenu(
                        title: "CHOOSE LIBRARY",
                        options: shelfOptions,
                        onSelect: { value in
                            selectedShelfID = value
                            query = ""
                            favoritesOnly = false
                            showsShelfMenu = false
                        },
                        onDismiss: { showsShelfMenu = false }
                    )
                }

                if showsClearAllConfirmation {
                    PixelConfirmationDialog(
                        title: "CLEAR ALL DOWNLOADS?",
                        message: "THIS REMOVES \(store.downloads.totalSizeText) FROM THIS DEVICE. "
                            + "THE SERVER COPIES STAY SAFE.",
                        actionTitle: "CLEAR ALL",
                        onConfirm: store.downloads.clearAll,
                        onDismiss: { showsClearAllConfirmation = false }
                    )
                }
            }
            #if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
            #endif
            .task {
                await store.loadLibraries()
                selectDefaultShelf()
            }
            .task(id: "\(selectedShelfID ?? "")-\(scenePhase)") {
                await refreshActiveShelf()
            }
            .onChange(of: store.libraries) { _, _ in
                selectDefaultShelf()
            }
        }
    }

}

extension LibraryView {
    private func statusPanel(itemCount: Int) -> some View {
        HStack(spacing: 12) {
            PixelCursor(isVisible: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(shelfTitle) // \(itemCountText(itemCount))")
                    .font(.pixel(.callout))
                    .lineLimit(2)
                Text(statusDetail)
                    .font(.pixel(.caption2))
                    .foregroundStyle(theme.accent)
            }
            Spacer(minLength: 8)
            Button {
                showsShelfMenu = true
            } label: {
                HStack(spacing: 6) {
                    Text(shelfTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("▼")
                        .accessibilityHidden(true)
                }
                .font(.pixel(.caption2))
                .foregroundStyle(theme.panel)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(theme.accent)
                .overlay { PixelFrame() }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Media library")
            .accessibilityValue(shelfTitle)
            .accessibilityIdentifier("library.shelf")
        }
        .foregroundStyle(theme.ink)
        .pixelPanel(padding: 12)
    }

    @ViewBuilder
    private func libraryContent(items: [MediaItem]) -> some View {
        switch activeState {
        case .idle where items.isEmpty,
            .loading where items.isEmpty:
            PixelStateView(
                title: selectedShelfID == nil ? "LOADING LIBRARIES..." : "LOADING \(shelfTitle)...",
                detail: "ASKING YOUR SERVER FOR TITLES.",
                showsProgress: true
            )

        case .failed(let message) where items.isEmpty:
            PixelStateView(title: "CONNECTION FAILED", detail: message, actionTitle: "TRY AGAIN") {
                Task { await reloadShelf(force: true) }
            }

        default:
            if items.isEmpty {
                PixelStateView(
                    title: !searchQuery.isEmpty ? "NO MATCH" : (favoritesOnly ? "NO FAVORITES" : "EMPTY LIBRARY"),
                    detail: emptyLibraryMessage
                )
            } else if selectedShelfID == Self.liveTVShelfID {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    LazyVStack(spacing: 14) {
                        ForEach(items) { channel in
                            LiveTVChannelRow(channel: channel, store: store, date: context.date)
                        }
                    }
                }
            } else {
                mediaGrid(items: items)
            }
        }
    }

    private func mediaGrid(items: [MediaItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(items) { item in
                mediaLink(for: item)
            }
        }
    }

    private func mediaLink(for item: MediaItem) -> some View {
        let offlineDownload =
            selectedShelfID == Self.offlineShelfID
            ? store.downloads.record(for: item.id)
            : nil
        return NavigationLink {
            MediaDetailView(
                item: item,
                store: store,
                offlineDownload: offlineDownload
            )
        } label: {
            MediaCard(
                item: item,
                store: store,
                offlineDownload: offlineDownload
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyLibraryMessage: String {
        guard searchQuery.isEmpty else { return "TRY ANOTHER SEARCH." }
        if favoritesOnly { return "TURN OFF THE FILTER AND USE A HEART TO ADD A FAVORITE." }
        switch selectedShelfID {
        case Self.liveTVShelfID: return "NO LIVE TV CHANNELS WERE FOUND."
        case Self.offlineShelfID: return "DOWNLOAD A TITLE TO PLAY WITHOUT THE SERVER."
        case nil where store.libraryState == .loaded: return "THIS SERVER HAS NO MEDIA LIBRARIES."
        default: return "NO PLAYABLE TITLES WERE FOUND IN THIS LIBRARY."
        }
    }

    private func itemCountText(_ count: Int) -> String {
        let noun: String
        switch selectedShelfID {
        case Self.liveTVShelfID: noun = count == 1 ? "CHANNEL" : "CHANNELS"
        case Self.offlineShelfID: noun = count == 1 ? "DOWNLOAD" : "DOWNLOADS"
        default: noun = count == 1 ? "ITEM" : "ITEMS"
        }
        return "\(count) \(noun)"
    }

    private func reloadShelf(force: Bool) async {
        if selectedShelfID == Self.liveTVShelfID {
            await store.loadLiveTV(force: force)
        } else if selectedShelfID != Self.offlineShelfID {
            if force { await store.loadLibraries(force: true) }
            guard let selectedLibrary else { return }
            await store.loadItems(in: selectedLibrary, force: force)
        }
    }

    private func refreshActiveShelf() async {
        guard scenePhase == .active else { return }
        await reloadShelf(force: selectedShelfID == Self.liveTVShelfID)
        guard selectedShelfID == Self.liveTVShelfID else { return }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            await store.loadLiveTV(force: true)
        }
    }

    private func selectDefaultShelf() {
        if selectedShelfID == Self.liveTVShelfID || selectedShelfID == Self.offlineShelfID {
            return
        }
        if selectedLibrary != nil { return }
        selectedShelfID = store.libraries.first.map { Self.libraryPrefix + $0.id }
    }

    private var statusDetail: String {
        if selectedShelfID == Self.offlineShelfID {
            return "\(store.downloads.totalSizeText) ON DEVICE"
        }
        return store.session?.username.uppercased() ?? "PLAYER"
    }
}
