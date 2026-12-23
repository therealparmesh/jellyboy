import XCTest
import os

@testable import jellyboy

extension JellyfinClientTests {
    func testChannelsDecodeCurrentProgramAndServerFavorites() async throws {
        let client = makeStubbedClient(
            returning:
                #"{"Items":[{"Id":"channel","Name":"News","Type":"TvChannel","Number":"8.1","UserData":{"IsFavorite":true,"PlaybackPositionTicks":230000000,"PlayedPercentage":50},"CurrentProgram":{"Id":"program","Name":"Evening News","StartDate":"2026-09-18T23:00:00.0000000Z","EndDate":"2026-09-19T00:00:00Z"}}]}"#
        )
        let channels = try await client.liveTVChannels(userID: "viewer")
        let channel = try XCTUnwrap(channels.first)
        let program = try XCTUnwrap(channel.currentProgram)
        let start = try XCTUnwrap(program.start)
        let end = try XCTUnwrap(program.end)

        XCTAssertEqual(channel.number, "8.1")
        XCTAssertEqual(channel.userData?.isFavorite, true)
        XCTAssertEqual(channel.resumeTicks, 0)
        XCTAssertEqual(channel.progress, 0)
        XCTAssertEqual(program.name, "Evening News")
        XCTAssertTrue(program.isAiring(at: start))
        XCTAssertFalse(program.isAiring(at: end))
        XCTAssertEqual(program.progress(at: start.addingTimeInterval(1_800)), 0.5)
        let request = try XCTUnwrap(JellyfinURLProtocolStub.lastRequest)
        let query = try XCTUnwrap(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(request.url?.path, "/LiveTv/Channels")
        XCTAssertTrue(query.contains(URLQueryItem(name: "userId", value: "viewer")))
        XCTAssertTrue(query.contains(URLQueryItem(name: "addCurrentProgram", value: "true")))
    }

    func testGuideIncludesOvernightProgramsAndExcludesAdjacentDays() async throws {
        let client = makeStubbedClient(
            returning:
                #"{"Items":[{"Id":"next-day","Name":"Tomorrow","StartDate":"2026-11-02T06:00:00Z","EndDate":"2026-11-02T07:00:00Z"},{"Id":"overnight","Name":"Late Movie","StartDate":"2026-11-01T04:30:00Z","EndDate":"2026-11-01T05:30:00Z"},{"Id":"ended","Name":"Yesterday","StartDate":"2026-11-01T04:00:00Z","EndDate":"2026-11-01T05:00:00Z"},{"Id":"news","Name":"News","StartDate":"2026-11-01T08:00:00-06:00","EndDate":"2026-11-01T09:00:00-06:00"}]}"#
        )
        let interval = DateInterval(
            start: try Date("2026-11-01T05:00:00Z", strategy: .iso8601),
            end: try Date("2026-11-02T06:00:00Z", strategy: .iso8601)
        )
        let programs = try await client.programs(channelID: "channel", userID: "viewer", interval: interval)

        XCTAssertEqual(programs.map(\.id), ["overnight", "news"])
        let request = try XCTUnwrap(JellyfinURLProtocolStub.lastRequest)
        let query = try XCTUnwrap(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(request.url?.path, "/LiveTv/Programs")
        XCTAssertTrue(query.contains(URLQueryItem(name: "channelIds", value: "channel")))
        XCTAssertTrue(query.contains(URLQueryItem(name: "minEndDate", value: "2026-11-01T05:00:00Z")))
        XCTAssertTrue(query.contains(URLQueryItem(name: "maxStartDate", value: "2026-11-02T06:00:00Z")))
        XCTAssertFalse(query.contains { $0.name == "minStartDate" })
    }

    func testProgramWithoutTimingDoesNotPretendToBeLive() throws {
        let program = try JSONDecoder().decode(
            LiveTVProgram.self, from: Data(#"{"Id":"unknown","Name":"Unknown schedule"}"#.utf8)
        )
        XCTAssertFalse(program.isAiring(at: .now))
        XCTAssertNil(program.start)
        XCTAssertEqual(program.progress(at: .now), 0)
    }

    func testFavoriteEndpointsSaveAndRemoveForTheSignedInUser() async throws {
        let client = makeStubbedClient(returning: #"{"IsFavorite":true}"#)
        let saved = try await client.setFavorite(itemID: "movie", userID: "viewer", isFavorite: true)
        XCTAssertEqual(saved.isFavorite, true)
        XCTAssertEqual(JellyfinURLProtocolStub.lastRequest?.httpMethod, "POST")
        XCTAssertEqual(JellyfinURLProtocolStub.lastRequest?.url?.path, "/Users/viewer/FavoriteItems/movie")
        XCTAssertTrue(
            JellyfinURLProtocolStub.lastRequest?.value(forHTTPHeaderField: "Authorization")?
                .contains("Token=\"token\"") == true)

        JellyfinURLProtocolStub.responseData = Data(#"{"IsFavorite":false}"#.utf8)
        let removed = try await client.setFavorite(itemID: "movie", userID: "viewer", isFavorite: false)
        XCTAssertEqual(removed.isFavorite, false)
        XCTAssertEqual(JellyfinURLProtocolStub.lastRequest?.httpMethod, "DELETE")
        XCTAssertEqual(JellyfinURLProtocolStub.lastRequest?.url?.path, "/Users/viewer/FavoriteItems/movie")
    }

    func testLowQualityLiveTVUsesServerConversionInsteadOfOversizedDirectPlay() async throws {
        let client = makeStubbedClient(
            returning:
                #"{"MediaSources":[{"Id":"live","Path":"https://tuner.example/live.ts","Container":"mpegts","Bitrate":8000000,"SupportsDirectPlay":true,"SupportsTranscoding":true,"TranscodingUrl":"/Videos/channel/master.m3u8","LiveStreamId":"live-id"}]}"#
        )
        let plan = try await client.playbackPlan(
            for: MediaItem(id: "channel", name: "Channel", type: "TvChannel"),
            userID: "viewer", quality: .mbps2
        )
        XCTAssertEqual(plan.method, .transcode)
        XCTAssertEqual(plan.engine, .native)
        XCTAssertEqual(plan.source.liveStreamID, "live-id")
        XCTAssertEqual(plan.url.path, "/Videos/channel/master.m3u8")
    }
}

final class LibraryStoreTests: XCTestCase {
    @MainActor
    func testChangingSessionDuringDiscoveryDoesNotSendCredentialsToTheOldServer() async throws {
        let store = try makeStore()
        store.session = nil
        let sent = expectation(description: "Discovery started")
        let gate = ResponseGate()
        JellyfinURLProtocolStub.responseHandler = { request in
            guard request.url?.path == "/System/Info/Public" else {
                XCTFail("A stale connection must not send an authentication request")
                return (401, Data())
            }
            sent.fulfill()
            await gate.wait()
            return (200, Data(#"{"Id":"server"}"#.utf8))
        }

        async let connection: Void = store.connect(server: "https://old.example", username: "viewer", password: "")
        await fulfillment(of: [sent], timeout: 3)
        store.openDemo()
        await gate.open()
        await connection
        XCTAssertTrue(store.isDemo)
        XCTAssertFalse(store.isConnecting)
        XCTAssertNil(store.connectionError)
        XCTAssertTrue(store.recentServerURLs.isEmpty)
    }

    @MainActor
    func testQueuedDownloadCannotStartForANewAccountAndCanBeRetried() async throws {
        let store = try makeStore()
        let item = MediaItem(id: "movie", name: "Movie", type: "Movie")
        let options = OfflineDownloadOptions(quality: .maximum, audioStreamIndex: nil, subtitleStreamIndex: nil)
        let unexpected = expectation(description: "Stale download must not contact the new account")
        unexpected.isInverted = true
        JellyfinURLProtocolStub.responseHandler = { _ in
            unexpected.fulfill()
            return (200, Data(#"{"MediaSources":[]}"#.utf8))
        }
        store.downloads.start(item: item, options: options, store: store)
        store.session = JellyfinSession(
            serverURL: "https://other.example", userID: "other", username: "Other",
            accessToken: "other-token", deviceID: "device", isDemo: false
        )
        await fulfillment(of: [unexpected], timeout: 0.2)
        XCTAssertNil(store.downloads.phase(for: item.id))
        XCTAssertTrue(store.downloads.listedItems.isEmpty)

        let retried = expectation(description: "A fresh download can start for the current account")
        JellyfinURLProtocolStub.responseHandler = { request in
            XCTAssertEqual(request.url?.host, "other.example")
            retried.fulfill()
            return (200, Data(#"{"MediaSources":[]}"#.utf8))
        }
        store.downloads.start(item: item, options: options, store: store)
        await fulfillment(of: [retried], timeout: 3)
        store.downloads.cancel(itemID: item.id)
    }

    @MainActor
    func testChangingAccountsClearsCachedMediaAndDiscardsAnOldChannelResponse() async throws {
        let store = try makeStore()
        let library = MediaLibrary(id: "movies", name: "Movies", collectionType: "movies")
        store.libraries = [library]
        JellyfinURLProtocolStub.responseData = Data(
            #"{"Items":[{"Id":"movie","Name":"Movie","Type":"Movie","UserData":{"IsFavorite":true}}]}"#.utf8)
        await store.loadItems(in: library)
        let movie = try XCTUnwrap(store.items(in: library).first)
        XCTAssertTrue(store.isFavorite(movie))

        JellyfinURLProtocolStub.responseData = Data(
            #"{"Items":[{"Id":"channel","Name":"News","Type":"TvChannel"}]}"#.utf8)
        await store.loadLiveTV()
        XCTAssertEqual(store.liveTVChannels.count, 1)
        let sent = expectation(description: "Old account's channel refresh started")
        let gate = ResponseGate()
        JellyfinURLProtocolStub.responseHandler = { _ in
            sent.fulfill()
            await gate.wait()
            return (200, Data(#"{"Items":[{"Id":"old-channel","Name":"Old","Type":"TvChannel"}]}"#.utf8))
        }
        async let refresh: Void = store.loadLiveTV(force: true)
        await fulfillment(of: [sent], timeout: 3)

        store.session = JellyfinSession(
            serverURL: "https://other.example", userID: "other", username: "Other",
            accessToken: "other-token", deviceID: "device", isDemo: false
        )
        await gate.open()
        await refresh
        XCTAssertTrue(store.libraries.isEmpty)
        XCTAssertTrue(store.items(in: library).isEmpty)
        XCTAssertTrue(store.liveTVChannels.isEmpty)
        XCTAssertEqual(store.libraryState, .idle)
        XCTAssertEqual(store.liveTVState, .idle)
        XCTAssertFalse(store.isFavorite(MediaItem(id: movie.id, name: "Other movie", type: "Movie")))
    }

    @MainActor
    func testClosingPlayerPreventsAQueuedRetryFromStartingAnotherRequest() async throws {
        let store = try makeStore()
        JellyfinURLProtocolStub.responseData = Data(#"{"MediaSources":[]}"#.utf8)
        let coordinator = PlaybackCoordinator()
        defer { coordinator.stop() }
        await coordinator.load(item: MediaItem(id: "movie", name: "Movie", type: "Movie"), store: store)
        guard case .failed = coordinator.state else {
            XCTFail("The empty source list should leave the player ready to retry")
            return
        }

        let unexpectedRequest = expectation(description: "A closed player must not retry")
        unexpectedRequest.isInverted = true
        JellyfinURLProtocolStub.responseHandler = { _ in
            unexpectedRequest.fulfill()
            return (200, Data(#"{"MediaSources":[]}"#.utf8))
        }
        coordinator.retry()
        coordinator.stop()
        await fulfillment(of: [unexpectedRequest], timeout: 0.2)
        XCTAssertEqual(coordinator.state, .idle)
        XCTAssertNil(coordinator.plan)
    }

    @MainActor
    func testCancelledLibraryLoadsCanBeRetriedWithoutForcingRefresh() async throws {
        let store = try makeStore()
        JellyfinURLProtocolStub.responseHandler = { _ in throw URLError(.cancelled) }
        await store.loadLibraries()
        XCTAssertEqual(store.libraryState, .idle)

        JellyfinURLProtocolStub.responseHandler = nil
        JellyfinURLProtocolStub.responseData = Data(
            #"{"Items":[{"Id":"movies","Name":"Movies","CollectionType":"movies"}]}"#.utf8)
        await store.loadLibraries()
        XCTAssertEqual(store.libraryState, .loaded)
        let library = try XCTUnwrap(store.libraries.first)

        JellyfinURLProtocolStub.responseHandler = { _ in throw URLError(.cancelled) }
        await store.loadItems(in: library)
        XCTAssertEqual(store.state(for: library), .idle)
        await store.loadLiveTV()
        XCTAssertEqual(store.liveTVState, .idle)

        JellyfinURLProtocolStub.responseHandler = nil
        JellyfinURLProtocolStub.responseData = Data(#"{"Items":[]}"#.utf8)
        await store.loadItems(in: library)
        await store.loadLiveTV()
        XCTAssertEqual(store.state(for: library), .loaded)
        XCTAssertEqual(store.liveTVState, .loaded)
    }

    @MainActor
    func testStoppingLiveTVPreservesChannelGuideInsteadOfFetchingResumeProgress() async throws {
        let store = try makeStore()
        JellyfinURLProtocolStub.responseData = Data(
            #"{"Items":[{"Id":"channel","Name":"News","Type":"TvChannel","Number":"8.1","CurrentProgram":{"Id":"program","Name":"News"}}]}"#
                .utf8)
        await store.loadLiveTV()
        let channel = try XCTUnwrap(store.liveTVChannels.first)
        let requestedPaths = OSAllocatedUnfairLock(initialState: [String]())
        JellyfinURLProtocolStub.responseHandler = { request in
            if let path = request.url?.path {
                requestedPaths.withLock { $0.append(path) }
            }
            return (204, Data())
        }

        await store.reportPlaybackStopped(
            PlaybackStopReport(
                itemID: channel.id, mediaSourceID: "source", positionTicks: 230_000_000,
                liveStreamID: "live", playSessionID: "session", failed: false
            ))
        XCTAssertEqual(requestedPaths.withLock { $0 }, ["/Sessions/Playing/Stopped"])
        XCTAssertEqual(store.liveTVChannels.first, channel)
        XCTAssertEqual(store.playbackRevision, 0)
    }

    @MainActor
    func testLoadedEmptyLiveTVLibraryIsNotReloaded() async throws {
        let store = try makeStore()
        store.liveTVState = .loaded
        let requestCount = OSAllocatedUnfairLock(initialState: 0)
        JellyfinURLProtocolStub.responseHandler = { _ in
            requestCount.withLock { $0 += 1 }
            return (200, Data(#"{"Items":[]}"#.utf8))
        }

        await store.loadLiveTV()

        XCTAssertEqual(requestCount.withLock { $0 }, 0)
        XCTAssertEqual(store.liveTVState, .loaded)
    }

    @MainActor
    func testReloadLibrariesRefreshesAlreadyLoadedLibrariesAndLiveTV() async throws {
        let store = try makeStore()
        let movies = MediaLibrary(id: "movies", name: "Movies", collectionType: "movies")
        let shows = MediaLibrary(id: "shows", name: "TV Shows", collectionType: "tvshows")
        store.libraries = [movies, shows]

        JellyfinURLProtocolStub.responseData = Data(
            #"{"Items":[{"Id":"movie-1","Name":"Old Movie","Type":"Movie"}]}"#.utf8
        )
        await store.loadItems(in: movies)
        XCTAssertEqual(store.items(in: movies).map(\.name), ["Old Movie"])
        XCTAssertEqual(store.state(for: shows), .idle)

        JellyfinURLProtocolStub.responseData = Data(
            #"{"Items":[{"Id":"channel-1","Name":"Old Channel","Type":"TvChannel"}]}"#.utf8
        )
        await store.loadLiveTV()
        XCTAssertEqual(store.liveTVChannels.map(\.name), ["Old Channel"])

        let requestedParentIDs = OSAllocatedUnfairLock(initialState: [String]())
        JellyfinURLProtocolStub.responseHandler = { request in
            switch request.url?.path {
            case "/Users/viewer/Views":
                return (
                    200,
                    Data(
                        #"{"Items":[{"Id":"movies","Name":"Movies","CollectionType":"movies"},{"Id":"shows","Name":"TV Shows","CollectionType":"tvshows"}]}"#
                            .utf8
                    )
                )
            case "/Items":
                let parentID =
                    URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "parentId" })?.value ?? ""
                requestedParentIDs.withLock { $0.append(parentID) }
                return (
                    200,
                    Data(#"{"Items":[{"Id":"movie-2","Name":"New Movie","Type":"Movie"}]}"#.utf8)
                )
            case "/LiveTv/Channels":
                return (
                    200,
                    Data(#"{"Items":[{"Id":"channel-2","Name":"New Channel","Type":"TvChannel"}]}"#.utf8)
                )
            default:
                XCTFail("Unexpected request path: \(request.url?.path ?? "<nil>")")
                return (404, Data())
            }
        }

        await store.reloadLibraries()

        XCTAssertEqual(store.libraryState, .loaded)
        XCTAssertEqual(requestedParentIDs.withLock { $0 }, ["movies"])
        XCTAssertEqual(store.items(in: movies).map(\.name), ["New Movie"])
        XCTAssertEqual(store.state(for: shows), .idle)
        XCTAssertEqual(store.liveTVChannels.map(\.name), ["New Channel"])
    }

    @MainActor
    func testFavoritesFollowServerConfirmationFailuresAndRefreshes() async throws {
        let store = try makeStore()
        let movie = MediaItem(id: "movie", name: "Movie", type: "Movie")
        let library = MediaLibrary(id: "movies", name: "Movies", collectionType: "movies")
        store.libraries = [library]
        JellyfinURLProtocolStub.responseData = Data(#"{"IsFavorite":true}"#.utf8)
        try await store.setFavorite(true, for: movie)
        XCTAssertTrue(store.isFavorite(movie))

        JellyfinURLProtocolStub.responseHandler = { _ in (403, Data()) }
        do {
            try await store.setFavorite(false, for: movie)
            XCTFail("A rejected update must not appear saved")
        } catch JellyfinError.http(let status, _) {
            XCTAssertEqual(status, 403)
        }
        XCTAssertTrue(store.isFavorite(movie))
        XCTAssertTrue(store.favoriteRequests.isEmpty)

        JellyfinURLProtocolStub.responseHandler = nil
        JellyfinURLProtocolStub.responseData = Data(
            #"{"Items":[{"Id":"movie","Name":"Movie","Type":"Movie","UserData":{"IsFavorite":false}}]}"#.utf8)
        await store.loadItems(in: library, force: true)
        XCTAssertFalse(store.isFavorite(movie))
    }

    @MainActor
    func testOldLibraryResponseCannotUndoANewerFavoriteChange() async throws {
        let store = try makeStore()
        let movie = MediaItem(id: "movie", name: "Movie", type: "Movie")
        let library = MediaLibrary(id: "movies", name: "Movies", collectionType: "movies")
        store.libraries = [library]
        let sent = expectation(description: "Library request sent")
        let gate = ResponseGate()
        JellyfinURLProtocolStub.responseHandler = { request in
            if request.httpMethod == "GET" {
                sent.fulfill()
                await gate.wait()
                return (
                    200,
                    Data(
                        #"{"Items":[{"Id":"movie","Name":"Movie","Type":"Movie","UserData":{"IsFavorite":false}}]}"#
                            .utf8)
                )
            }
            return (200, Data(#"{"IsFavorite":true}"#.utf8))
        }

        async let refresh: Void = store.loadItems(in: library, force: true)
        await fulfillment(of: [sent], timeout: 3)
        do {
            try await store.setFavorite(true, for: movie)
        } catch {
            await gate.open()
            throw error
        }
        await gate.open()
        await refresh
        XCTAssertTrue(store.isFavorite(movie))
    }

    @MainActor
    func testPendingFavoriteDoesNotChangeUIOrLeakIntoAnotherAccount() async throws {
        let store = try makeStore()
        let movie = MediaItem(id: "movie", name: "Movie", type: "Movie")
        let sent = expectation(description: "Favorite request sent")
        let gate = ResponseGate()
        JellyfinURLProtocolStub.responseHandler = { _ in
            sent.fulfill()
            await gate.wait()
            return (200, Data(#"{"IsFavorite":true}"#.utf8))
        }

        async let update: Void = store.setFavorite(true, for: movie)
        await fulfillment(of: [sent], timeout: 3)
        XCTAssertFalse(store.isFavorite(movie))
        XCTAssertTrue(store.favoriteRequests.contains(movie.id))
        store.session = nil
        await gate.open()
        do {
            try await update
            XCTFail("An old account's response must be discarded")
        } catch is CancellationError {}
        XCTAssertFalse(store.isFavorite(movie))
        XCTAssertTrue(store.favoriteRequests.isEmpty)
    }

    @MainActor
    private func makeStore() throws -> AppStore {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JellyfinURLProtocolStub.self]
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suiteName = "jellyboy-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock {
            JellyfinURLProtocolStub.reset()
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: directory)
        }
        let store = AppStore(
            restoreSession: false, downloads: OfflineDownloadStore(rootURL: directory),
            userDefaults: defaults,
            urlSession: URLSession(configuration: configuration)
        )
        store.session = JellyfinSession(
            serverURL: "https://media.example", userID: "viewer", username: "Viewer",
            accessToken: "token", deviceID: "device", isDemo: false
        )
        return store
    }
}

private actor ResponseGate {
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var isOpen = false

    func wait() async {
        guard !isOpen, !Task.isCancelled else { return }
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if isOpen || Task.isCancelled {
                    continuation.resume()
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: id) }
        }
    }

    func open() {
        isOpen = true
        let pending = waiters.values
        waiters.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }

    private func cancelWaiter(id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
    }
}

final class JellyfinURLProtocolStub: URLProtocol {
    typealias ResponseHandler = (URLRequest) async throws -> (Int, Data)

    private struct State: @unchecked Sendable {
        var responseData = Data()
        var responseURL: URL?
        var lastRequest: URLRequest?
        var lastRequestBody: Data?
        var responseHandler: ResponseHandler?
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    static var responseData: Data {
        get { state.withLock { $0.responseData } }
        set { state.withLock { $0.responseData = newValue } }
    }

    static var responseURL: URL? {
        get { state.withLock { $0.responseURL } }
        set { state.withLock { $0.responseURL = newValue } }
    }

    static var lastRequest: URLRequest? {
        get { state.withLock { $0.lastRequest } }
        set { state.withLock { $0.lastRequest = newValue } }
    }

    static var lastRequestBody: Data? {
        get { state.withLock { $0.lastRequestBody } }
        set { state.withLock { $0.lastRequestBody = newValue } }
    }

    static var responseHandler: ResponseHandler? {
        get { state.withLock { $0.responseHandler } }
        set { state.withLock { $0.responseHandler = newValue } }
    }

    private let loadingTask = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    static func reset() {
        state.withLock { $0 = State() }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        let body = request.httpBody ?? request.httpBodyStream.flatMap(Self.read)
        let (handler, data, configuredURL) = Self.state.withLock { state in
            state.lastRequest = request
            state.lastRequestBody = body
            return (state.responseHandler, state.responseData, state.responseURL)
        }
        guard let url = configuredURL ?? request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let task = Task {
            do {
                let (status, responseBody) = try await handler?(request) ?? (200, data)
                try Task.checkCancellation()
                guard
                    let response = HTTPURLResponse(
                        url: url,
                        statusCode: status,
                        httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": "application/json"]
                    )
                else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                    return
                }
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: responseBody)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                guard !Task.isCancelled else { return }
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
        loadingTask.withLock { $0 = task }
    }

    override func stopLoading() {
        loadingTask.withLock { task in
            task?.cancel()
            task = nil
        }
    }

    private static func read(_ stream: InputStream) -> Data? {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count >= 0 else { return nil }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }
}
