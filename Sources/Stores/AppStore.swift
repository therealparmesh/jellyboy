import Foundation
import Observation

struct RecentServerHistory {
    static let maximumCount = 3

    private static func isSameServer(_ lhs: String, _ rhs: String) -> Bool {
        guard let left = URLComponents(string: lhs),
            let right = URLComponents(string: rhs)
        else { return false }

        return left.hasSameOrigin(as: right)
            && left.percentEncodedPath == right.percentEncodedPath
    }

    static func sanitized(_ values: [String]) -> [String] {
        values.reduce(into: [String]()) { result, value in
            guard let normalized = try? JellyfinClient.normalizeServer(value).absoluteString,
                !result.contains(where: { isSameServer($0, normalized) })
            else {
                return
            }
            result.append(normalized)
        }
        .prefix(maximumCount)
        .map(\.self)
    }

    static func adding(_ value: String, to existing: [String]) -> [String] {
        guard let normalized = try? JellyfinClient.normalizeServer(value).absoluteString else {
            return sanitized(existing)
        }
        return sanitized(
            [normalized]
                + existing.filter {
                    !isSameServer($0, normalized)
                }
        )
    }
}

@MainActor
@Observable
final class AppStore {
    enum LibraryState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    var session: JellyfinSession? {
        didSet {
            if session != oldValue {
                librariesLoadID = UUID()
                libraryItemLoadIDs = [:]
                liveTVLoadID = UUID()
                libraries = []
                libraryItems = [:]
                liveTVChannels = []
                libraryState = .idle
                libraryItemStates = [:]
                liveTVState = .idle
                playbackRevision = 0
                favoriteStates = [:]
                favoriteRequests = []
                favoriteRevision &+= 1
            }
        }
    }
    var libraries: [MediaLibrary] = []
    private(set) var libraryItems: [String: [MediaItem]] = [:]
    var liveTVChannels: [MediaItem] = []
    var libraryState: LibraryState = .idle
    private(set) var libraryItemStates: [String: LibraryState] = [:]
    var liveTVState: LibraryState = .idle
    var connectionError: String?
    var isConnecting = false
    private(set) var playbackRevision = 0
    private(set) var recentServerURLs: [String]
    private(set) var favoriteRequests: Set<String> = []
    private var favoriteStates: [String: Bool] = [:]

    let downloads: OfflineDownloadStore

    @ObservationIgnored private let keychain = KeychainSessionStore()
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let urlSession: URLSession
    @ObservationIgnored private var favoriteRevision = 0
    @ObservationIgnored private var librariesLoadID = UUID()
    @ObservationIgnored private var libraryItemLoadIDs: [String: UUID] = [:]
    @ObservationIgnored private var liveTVLoadID = UUID()

    private static let recentServersKey = "jellyboy.recent-servers"

    init(
        restoreSession: Bool = true,
        downloads: OfflineDownloadStore? = nil,
        userDefaults: UserDefaults = .standard,
        urlSession: URLSession = .shared
    ) {
        self.userDefaults = userDefaults
        self.urlSession = urlSession
        self.downloads = downloads ?? OfflineDownloadStore()
        let storedServers = userDefaults.stringArray(forKey: Self.recentServersKey) ?? []
        recentServerURLs = RecentServerHistory.sanitized(storedServers)
        if recentServerURLs != storedServers {
            if recentServerURLs.isEmpty {
                userDefaults.removeObject(forKey: Self.recentServersKey)
            } else {
                userDefaults.set(recentServerURLs, forKey: Self.recentServersKey)
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--demo")
            || ProcessInfo.processInfo.arguments.contains("--demo-player")
        {
            openDemo()
        } else if restoreSession {
            session = try? keychain.load()
            if let session, !session.isDemo {
                rememberServer(session.serverURL)
            }
        }
    }

    var isConnected: Bool { session != nil }
    var isDemo: Bool { session?.isDemo == true }

    func connect(server: String, username: String, password: String) async {
        guard !isConnecting else { return }
        isConnecting = true
        connectionError = nil
        let previousSession = session
        defer { isConnecting = false }

        do {
            let baseURL = try JellyfinClient.normalizeServer(server)
            let discoveryClient = JellyfinClient(
                baseURL: baseURL,
                deviceID: InstallIdentity.current,
                urlSession: urlSession
            )
            let resolvedURL = try await discoveryClient.resolvedServerURL()
            try Task.checkCancellation()
            guard session == previousSession else { return }
            let client = JellyfinClient(
                baseURL: resolvedURL,
                deviceID: InstallIdentity.current,
                urlSession: urlSession
            )
            let authenticated = try await client.authenticate(
                username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            try Task.checkCancellation()
            guard session == previousSession else { return }
            try keychain.save(authenticated)
            rememberServer(authenticated.serverURL)
            session = authenticated
            await loadLibraries()
        } catch is CancellationError {
            return
        } catch {
            guard session == previousSession, !Task.isCancelled else { return }
            connectionError = (error as? LocalizedError)?.errorDescription ?? "CONNECTION FAILED."
        }
    }

    func loadLibraries(force: Bool = false) async {
        guard let session else { return }
        if session.isDemo {
            libraries = MediaLibrary.sampleLibraries
            libraryItems = Dictionary(uniqueKeysWithValues: libraries.map { ($0.id, $0.sampleItems) })
            libraryItemStates = Dictionary(uniqueKeysWithValues: libraries.map { ($0.id, .loaded) })
            libraryState = .loaded
            return
        }
        if !force, libraryState == .loading || libraryState == .loaded { return }
        guard let client = client(for: session) else {
            libraryState = .failed("THE SAVED SERVER IS INVALID.")
            return
        }

        libraryState = .loading
        let loadID = UUID()
        librariesLoadID = loadID
        do {
            let loadedLibraries = try await client.libraries(userID: session.userID)
            guard librariesLoadID == loadID, self.session == session else { return }
            let libraryIDs = Set(loadedLibraries.map(\.id))
            libraries = loadedLibraries
            libraryItems = libraryItems.filter { libraryIDs.contains($0.key) }
            libraryItemStates = libraryItemStates.filter { libraryIDs.contains($0.key) }
            libraryState = .loaded
        } catch is CancellationError {
            if librariesLoadID == loadID, self.session == session { libraryState = .idle }
            return
        } catch {
            guard librariesLoadID == loadID, self.session == session else { return }
            libraryState = .failed(
                (error as? LocalizedError)?.errorDescription ?? "LIBRARY LOAD FAILED."
            )
        }
    }

    func reloadLibraries() async {
        guard let session else { return }
        let loadedLibraryIDs = Set(libraryItems.keys).union(
            libraryItemStates.compactMap { $0.value == .idle ? nil : $0.key }
        )
        let shouldReloadLiveTV = liveTVState != .idle

        await loadLibraries(force: true)
        guard self.session == session, !session.isDemo, libraryState == .loaded else { return }

        let librariesToReload = libraries.filter { loadedLibraryIDs.contains($0.id) }
        await withTaskGroup(of: Void.self) { group in
            for library in librariesToReload {
                group.addTask {
                    await self.loadItems(in: library, force: true)
                }
            }
            if shouldReloadLiveTV {
                group.addTask {
                    await self.loadLiveTV(force: true)
                }
            }
        }
    }

    func loadItems(in library: MediaLibrary, force: Bool = false) async {
        guard let session else { return }
        if session.isDemo {
            libraryItems[library.id] = library.sampleItems
            libraryItemStates[library.id] = .loaded
            return
        }
        if !force,
            libraryItems[library.id] != nil || libraryItemStates[library.id] == .loading
        {
            return
        }
        guard let client = client(for: session) else {
            libraryItemStates[library.id] = .failed("THE SAVED SERVER IS INVALID.")
            return
        }

        libraryItemStates[library.id] = .loading
        let loadID = UUID()
        libraryItemLoadIDs[library.id] = loadID
        let revision = favoriteRevision
        do {
            let loadedItems = try await client.items(in: library, userID: session.userID)
            guard libraryItemLoadIDs[library.id] == loadID,
                self.session == session,
                libraries.contains(where: { $0.id == library.id })
            else {
                return
            }
            libraryItems[library.id] = loadedItems
            updateFavorites(from: loadedItems, revision: revision)
            libraryItemStates[library.id] = .loaded
        } catch is CancellationError {
            if libraryItemLoadIDs[library.id] == loadID, self.session == session {
                libraryItemStates[library.id] = .idle
            }
            return
        } catch {
            guard libraryItemLoadIDs[library.id] == loadID, self.session == session else { return }
            libraryItemStates[library.id] = .failed(
                (error as? LocalizedError)?.errorDescription ?? "LIBRARY ITEMS FAILED TO LOAD."
            )
        }
    }

    func items(in library: MediaLibrary) -> [MediaItem] {
        libraryItems[library.id] ?? []
    }

    func currentItem(for fallback: MediaItem) -> MediaItem {
        for items in libraryItems.values {
            if let item = items.first(where: { $0.id == fallback.id }) { return item }
        }
        return liveTVChannels.first(where: { $0.id == fallback.id }) ?? fallback
    }

    func state(for library: MediaLibrary) -> LibraryState {
        libraryItemStates[library.id] ?? .idle
    }

    func episodes(for series: MediaItem) async throws -> [MediaItem] {
        guard let session else { return [] }
        if session.isDemo {
            return MediaItem.sampleEpisodes.filter { $0.seriesID == series.id }
        }
        guard let client = client(for: session) else { throw JellyfinError.invalidServer }
        let revision = favoriteRevision
        let items = try await client.episodes(seriesID: series.id, userID: session.userID)
        guard self.session == session else { throw CancellationError() }
        updateFavorites(from: items, revision: revision)
        return items
    }

    func nextUp(for series: MediaItem) async throws -> MediaItem? {
        guard let session else { return nil }
        if session.isDemo {
            return MediaItem.sampleEpisodes.first { $0.seriesID == series.id }
        }
        guard let client = client(for: session) else { throw JellyfinError.invalidServer }
        let revision = favoriteRevision
        let item = try await client.nextUp(seriesID: series.id, userID: session.userID)
        guard self.session == session else { throw CancellationError() }
        if let item { updateFavorites(from: [item], revision: revision) }
        return item
    }

    func loadLiveTV(force: Bool = false) async {
        guard let session else { return }
        if session.isDemo {
            liveTVChannels = MediaItem.sampleLiveTV
            liveTVState = .loaded
            return
        }
        if !force, liveTVState == .loading || liveTVState == .loaded { return }
        guard let client = client(for: session) else {
            liveTVState = .failed("THE SAVED SERVER IS INVALID.")
            return
        }

        liveTVState = .loading
        let loadID = UUID()
        liveTVLoadID = loadID
        let revision = favoriteRevision
        do {
            let loadedChannels = try await client.liveTVChannels(userID: session.userID)
            guard liveTVLoadID == loadID, self.session == session else { return }
            liveTVChannels = loadedChannels
            updateFavorites(from: loadedChannels, revision: revision)
            liveTVState = .loaded
        } catch is CancellationError {
            if liveTVLoadID == loadID, self.session == session { liveTVState = .idle }
            return
        } catch {
            guard liveTVLoadID == loadID, self.session == session else { return }
            liveTVState = .failed(
                (error as? LocalizedError)?.errorDescription ?? "LIVE TV LOAD FAILED."
            )
        }
    }

    func imageRequest(for item: MediaItem, maxWidth: Int = 480) -> URLRequest? {
        guard let session, !session.isDemo, let client = client(for: session) else { return nil }
        return client.imageRequest(for: item, maxWidth: maxWidth)
    }
}

extension AppStore {
    func playbackPlan(
        for item: MediaItem,
        quality: PlaybackQuality,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        allowDirectPlay: Bool = true
    ) async throws -> PlaybackPlan {
        guard let session, !session.isDemo, let client = client(for: session) else {
            throw JellyfinError.invalidServer
        }
        return try await client.playbackPlan(
            for: item,
            userID: session.userID,
            quality: quality,
            audioStreamIndex: audioStreamIndex,
            subtitleStreamIndex: subtitleStreamIndex,
            allowDirectPlay: allowDirectPlay
        )
    }

    func playbackAssetURL(from serverPath: String) -> URL? {
        guard let session, !session.isDemo, let client = client(for: session) else { return nil }
        return client.authenticatedURL(from: serverPath)
    }

    func offlineChoices(for item: MediaItem) async throws -> PlaybackMediaSource {
        guard let session, !session.isDemo, let client = client(for: session) else {
            throw JellyfinError.invalidServer
        }
        return try await client.offlineChoices(for: item, userID: session.userID)
    }

    func offlinePreparation(
        for item: MediaItem,
        options: OfflineDownloadOptions
    ) async throws -> OfflinePreparation {
        guard let session, !session.isDemo, let client = client(for: session) else {
            throw JellyfinError.invalidServer
        }
        return try await client.offlinePreparation(
            for: item,
            userID: session.userID,
            options: options
        )
    }

    func closeLiveStream(_ liveStreamID: String) async {
        guard let session, !session.isDemo, let client = client(for: session) else { return }
        try? await client.closeLiveStream(liveStreamID)
    }

    func reportPlaybackStarted(_ report: PlaybackProgressReport) async {
        guard let session, !session.isDemo, let client = client(for: session) else { return }
        try? await client.reportPlaybackStarted(report)
    }

    func reportPlaybackProgress(_ report: PlaybackProgressReport) async {
        guard let session, !session.isDemo, let client = client(for: session) else { return }
        try? await client.reportPlaybackProgress(report)
    }

    func reportPlaybackStopped(_ report: PlaybackStopReport) async {
        guard let session, !session.isDemo, let client = client(for: session) else { return }
        try? await client.reportPlaybackStopped(report)
        guard self.session == session,
            !liveTVChannels.contains(where: { $0.id == report.itemID })
        else { return }
        let updatedItem = try? await client.item(id: report.itemID, userID: session.userID)
        guard self.session == session else { return }
        if let updatedItem { replaceCachedItem(updatedItem) }
        playbackRevision &+= 1
    }

    func openDemo() {
        session = .demo()
        libraries = MediaLibrary.sampleLibraries
        libraryItems = Dictionary(uniqueKeysWithValues: libraries.map { ($0.id, $0.sampleItems) })
        libraryItemStates = Dictionary(uniqueKeysWithValues: libraries.map { ($0.id, .loaded) })
        liveTVChannels = MediaItem.sampleLiveTV
        libraryState = .loaded
        liveTVState = .loaded
        connectionError = nil
    }

    @discardableResult
    func signOut() -> Bool {
        do {
            try keychain.clear()
        } catch {
            connectionError = "THE SAVED LOGIN COULDN'T BE REMOVED."
            return false
        }
        session = nil
        connectionError = nil
        return true
    }

    func clearRecentServers() {
        recentServerURLs = []
        userDefaults.removeObject(forKey: Self.recentServersKey)
    }

    private func rememberServer(_ value: String) {
        recentServerURLs = RecentServerHistory.adding(value, to: recentServerURLs)
        userDefaults.set(recentServerURLs, forKey: Self.recentServersKey)
    }

    private func client(for session: JellyfinSession) -> JellyfinClient? {
        guard let baseURL = session.baseURL else { return nil }
        return JellyfinClient(
            baseURL: baseURL,
            accessToken: session.accessToken,
            deviceID: session.deviceID,
            urlSession: urlSession
        )
    }

    private func replaceCachedItem(_ item: MediaItem) {
        for libraryID in Array(libraryItems.keys) {
            guard let index = libraryItems[libraryID]?.firstIndex(where: { $0.id == item.id }) else {
                continue
            }
            libraryItems[libraryID]?[index] = item
        }
    }

    static func previewLibrary() -> AppStore {
        let store = AppStore(restoreSession: false)
        store.openDemo()
        return store
    }

    static func previewSignedOut() -> AppStore {
        AppStore(restoreSession: false)
    }
}

extension AppStore {
    func isFavorite(_ item: MediaItem) -> Bool {
        favoriteStates[item.id] ?? item.userData?.isFavorite ?? false
    }

    func setFavorite(_ isFavorite: Bool, for item: MediaItem) async throws {
        guard let session else { throw JellyfinError.invalidServer }
        guard !favoriteRequests.contains(item.id) else { return }
        favoriteStates[item.id] = self.isFavorite(item)
        favoriteRequests.insert(item.id)
        favoriteRevision &+= 1
        defer {
            if self.session == session {
                favoriteRequests.remove(item.id)
                favoriteRevision &+= 1
            }
        }

        if session.isDemo {
            favoriteStates[item.id] = isFavorite
            return
        }
        guard let client = client(for: session) else { throw JellyfinError.invalidServer }
        let data = try await client.setFavorite(itemID: item.id, userID: session.userID, isFavorite: isFavorite)
        guard self.session == session else { throw CancellationError() }
        guard let confirmed = data.isFavorite else { throw JellyfinError.invalidResponse }
        favoriteStates[item.id] = confirmed
    }

    private func updateFavorites(from items: [MediaItem], revision: Int) {
        guard revision == favoriteRevision else { return }
        var values: [String: Bool] = [:]
        for item in items where !favoriteRequests.contains(item.id) {
            if let value = item.userData?.isFavorite { values[item.id] = value }
        }
        favoriteStates.merge(values) { _, latest in latest }
    }

    func programs(for channel: MediaItem, on date: Date) async throws -> [LiveTVProgram] {
        guard let session else { throw JellyfinError.invalidServer }
        if session.isDemo { return LiveTVProgram.samples(on: date) }
        guard let client = client(for: session),
            let interval = Calendar.current.dateInterval(of: .day, for: date)
        else { throw JellyfinError.invalidServer }
        return try await client.programs(channelID: channel.id, userID: session.userID, interval: interval)
    }
}
