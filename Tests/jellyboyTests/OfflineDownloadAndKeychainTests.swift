import XCTest

@testable import jellyboy

final class OfflineDownloadPipelineTests: XCTestCase {
    private struct DownloadEnvironment {
        let store: AppStore
        let downloads: OfflineDownloadStore
        let rootURL: URL
    }

    private struct ExtensionCase {
        let id: String
        let container: String
        let expectedFilename: String
    }

    @MainActor
    func testSuccessfulDownloadPersistsMediaSubtitlePosterAndManifest() async throws {
        let env = try makeDownloadEnvironment()
        let (store, downloads, rootURL) = (env.store, env.downloads, env.rootURL)
        let item = MediaItem(
            id: "movie-1",
            name: "Moon Harbor",
            type: "Movie",
            imageTags: ["Primary": "poster-tag"]
        )
        let mediaData = Data("fake-mp4-media-payload".utf8)
        let subtitleData = Data("WEBVTT\n\n00:00.000 --> 00:01.000\nHello\n".utf8)
        let posterData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        JellyfinURLProtocolStub.responseHandler = { request in
            switch request.url?.path {
            case "/Items/movie-1/PlaybackInfo":
                return (
                    200,
                    Data(
                        #"{"MediaSources":[{"Id":"src-1","Container":"mp4","SupportsDirectPlay":true,"MediaStreams":[{"Index":1,"Type":"Audio","Codec":"aac","Language":"eng"},{"Index":3,"Type":"Subtitle","Codec":"subrip","Language":"eng","IsExternal":true}]}],"PlaySessionId":"ps-1"}"#
                            .utf8
                    )
                )
            case "/Videos/movie-1/stream":
                return (200, mediaData)
            case "/Videos/movie-1/src-1/Subtitles/3/Stream.vtt":
                return (200, subtitleData)
            case "/Items/movie-1/Images/Primary":
                return (200, posterData)
            default:
                return (404, Data())
            }
        }

        downloads.start(
            item: item,
            options: OfflineDownloadOptions(
                quality: .maximum,
                audioStreamIndex: 1,
                subtitleStreamIndex: 3
            ),
            store: store
        )

        try await waitUntil {
            downloads.record(for: item.id) != nil && downloads.phase(for: item.id) == nil
        }

        XCTAssertNil(downloads.phase(for: item.id))
        let record = try XCTUnwrap(downloads.record(for: item.id))
        XCTAssertEqual(record.mediaFilename, "media.mp4")
        XCTAssertEqual(record.subtitleFilename, "subtitle.vtt")
        XCTAssertEqual(record.posterFilename, "poster.img")
        XCTAssertEqual(
            record.byteCount,
            Int64(mediaData.count + subtitleData.count + posterData.count)
        )
        XCTAssertEqual(try Data(contentsOf: downloads.mediaURL(for: record)), mediaData)
        XCTAssertEqual(
            try Data(contentsOf: XCTUnwrap(downloads.subtitleURL(for: record))),
            subtitleData
        )
        XCTAssertEqual(
            try Data(contentsOf: XCTUnwrap(downloads.posterURL(for: record))),
            posterData
        )

        let reloaded = OfflineDownloadStore(rootURL: rootURL)
        XCTAssertEqual(reloaded.records.count, 1)
        XCTAssertEqual(reloaded.record(for: item.id)?.id, record.id)
        XCTAssertEqual(reloaded.record(for: item.id)?.byteCount, record.byteCount)
    }

    @MainActor
    func testRedownloadingItemAtomicallyReplacesExistingRecordAndDirectory() async throws {
        let env = try makeDownloadEnvironment()
        let (store, downloads, rootURL) = (env.store, env.downloads, env.rootURL)
        let item = MediaItem(id: "movie-replace", name: "Replaceable", type: "Movie")
        let firstPayload = Data("version-one-bytes".utf8)
        let secondPayload = Data("version-two-updated-bytes".utf8)
        var currentPayload = firstPayload

        JellyfinURLProtocolStub.responseHandler = { request in
            switch request.url?.path {
            case "/Items/movie-replace/PlaybackInfo":
                return (
                    200,
                    Data(
                        #"{"MediaSources":[{"Id":"src-1","Container":"mp4","SupportsDirectPlay":true,"MediaStreams":[{"Index":1,"Type":"Audio","Codec":"aac"}]}]}"#
                            .utf8
                    )
                )
            case "/Videos/movie-replace/stream":
                return (200, currentPayload)
            default:
                return (404, Data())
            }
        }

        let options = OfflineDownloadOptions(
            quality: .maximum,
            audioStreamIndex: 1,
            subtitleStreamIndex: nil
        )
        downloads.start(item: item, options: options, store: store)
        try await waitUntil {
            downloads.record(for: item.id) != nil && downloads.phase(for: item.id) == nil
        }

        let firstRecord = try XCTUnwrap(downloads.record(for: item.id))
        let firstDirectory = firstRecord.directoryURL(in: rootURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstDirectory.path))
        XCTAssertEqual(try Data(contentsOf: downloads.mediaURL(for: firstRecord)), firstPayload)

        currentPayload = secondPayload
        downloads.start(item: item, options: options, store: store)
        try await waitUntil {
            downloads.record(for: item.id)?.id != firstRecord.id
                && downloads.phase(for: item.id) == nil
        }

        XCTAssertEqual(downloads.records.count, 1)
        let secondRecord = try XCTUnwrap(downloads.record(for: item.id))
        XCTAssertNotEqual(secondRecord.id, firstRecord.id)
        XCTAssertEqual(secondRecord.byteCount, Int64(secondPayload.count))
        XCTAssertEqual(try Data(contentsOf: downloads.mediaURL(for: secondRecord)), secondPayload)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstDirectory.path))

        let reloaded = OfflineDownloadStore(rootURL: rootURL)
        XCTAssertEqual(reloaded.records.map(\.id), [secondRecord.id])
    }

    @MainActor
    func testZeroByteMediaResponseFailsCleanlyWithoutLeavingFiles() async throws {
        let env = try makeDownloadEnvironment()
        let (store, downloads, rootURL) = (env.store, env.downloads, env.rootURL)
        let item = MediaItem(id: "movie-empty", name: "Empty", type: "Movie")

        JellyfinURLProtocolStub.responseHandler = { request in
            switch request.url?.path {
            case "/Items/movie-empty/PlaybackInfo":
                return (
                    200,
                    Data(
                        #"{"MediaSources":[{"Id":"src-empty","Container":"mp4","SupportsDirectPlay":true}]}"#
                            .utf8
                    )
                )
            case "/Videos/movie-empty/stream":
                return (200, Data())
            default:
                return (404, Data())
            }
        }

        downloads.start(
            item: item,
            options: OfflineDownloadOptions(
                quality: .maximum,
                audioStreamIndex: nil,
                subtitleStreamIndex: nil
            ),
            store: store
        )

        try await waitUntil {
            if case .failed = downloads.phase(for: item.id) { return true }
            return false
        }

        XCTAssertEqual(
            downloads.phase(for: item.id),
            .failed(OfflineDownloadError.invalidResponse.errorDescription ?? "")
        )
        XCTAssertNil(downloads.record(for: item.id))
        let remaining = try FileManager.default.contentsOfDirectory(atPath: rootURL.path)
        XCTAssertTrue(remaining.isEmpty)
    }

    @MainActor
    func testNon2xxMediaResponseFailsCleanlyWithoutLeavingFiles() async throws {
        let env = try makeDownloadEnvironment()
        let (store, downloads, rootURL) = (env.store, env.downloads, env.rootURL)
        let item = MediaItem(id: "movie-500", name: "Broken", type: "Movie")

        JellyfinURLProtocolStub.responseHandler = { request in
            switch request.url?.path {
            case "/Items/movie-500/PlaybackInfo":
                return (
                    200,
                    Data(
                        #"{"MediaSources":[{"Id":"src-500","Container":"mp4","SupportsDirectPlay":true}]}"#
                            .utf8
                    )
                )
            case "/Videos/movie-500/stream":
                return (500, Data("internal server error".utf8))
            default:
                return (404, Data())
            }
        }

        downloads.start(
            item: item,
            options: OfflineDownloadOptions(
                quality: .maximum,
                audioStreamIndex: nil,
                subtitleStreamIndex: nil
            ),
            store: store
        )

        try await waitUntil {
            if case .failed = downloads.phase(for: item.id) { return true }
            return false
        }

        XCTAssertEqual(
            downloads.phase(for: item.id),
            .failed(OfflineDownloadError.invalidResponse.errorDescription ?? "")
        )
        XCTAssertNil(downloads.record(for: item.id))
        let remaining = try FileManager.default.contentsOfDirectory(atPath: rootURL.path)
        XCTAssertTrue(remaining.isEmpty)
    }

    @MainActor
    func testSafeFileExtensionSanitizationAndDeleteDownload() async throws {
        let env = try makeDownloadEnvironment()
        let (store, downloads, rootURL) = (env.store, env.downloads, env.rootURL)
        let cases = [
            ExtensionCase(id: "ext-1", container: "M4V, mp4", expectedFilename: "media.m4v"),
            ExtensionCase(id: "ext-2", container: "../m.k-v!@#", expectedFilename: "media.mkv"),
            ExtensionCase(id: "ext-3", container: "///...", expectedFilename: "media.media"),
        ]

        for testCase in cases {
            let item = MediaItem(id: testCase.id, name: testCase.id, type: "Movie")
            JellyfinURLProtocolStub.responseHandler = { request in
                if request.url?.path == "/Items/\(testCase.id)/PlaybackInfo" {
                    return (
                        200,
                        Data(
                            #"{"MediaSources":[{"Id":"src","Container":"\#(testCase.container)","SupportsDirectPlay":true}]}"#
                                .utf8
                        )
                    )
                }
                if request.url?.path == "/Videos/\(testCase.id)/stream" {
                    return (200, Data("bytes".utf8))
                }
                return (404, Data())
            }

            downloads.start(
                item: item,
                options: OfflineDownloadOptions(
                    quality: .maximum,
                    audioStreamIndex: nil,
                    subtitleStreamIndex: nil
                ),
                store: store
            )
            try await waitUntil {
                downloads.record(for: item.id) != nil && downloads.phase(for: item.id) == nil
            }
            let record = try XCTUnwrap(downloads.record(for: item.id))
            XCTAssertEqual(record.mediaFilename, testCase.expectedFilename)
        }

        let firstRecord = try XCTUnwrap(downloads.record(for: "ext-1"))
        let firstDirectory = firstRecord.directoryURL(in: rootURL)
        downloads.remove(firstRecord)
        XCTAssertNil(downloads.record(for: "ext-1"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstDirectory.path))

        let reloaded = OfflineDownloadStore(rootURL: rootURL)
        XCTAssertEqual(Set(reloaded.records.map(\.item.id)), ["ext-2", "ext-3"])

        for record in downloads.records {
            downloads.remove(record)
        }
        XCTAssertTrue(downloads.records.isEmpty)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: rootURL.appendingPathComponent("manifest.json").path
            )
        )
    }

    @MainActor
    func testNormalizeContainerNameMatchesMixedCaseDirectory() throws {
        let parentURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("jellyboy-mixed-case-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parentURL) }
        try FileManager.default.createDirectory(at: parentURL, withIntermediateDirectories: true)

        let mixedURL = parentURL.appendingPathComponent("JeLlYbOy", isDirectory: true)
        let targetURL = parentURL.appendingPathComponent("jellyboy", isDirectory: true)
        try FileManager.default.createDirectory(at: mixedURL, withIntermediateDirectories: true)
        try Data("ok".utf8).write(to: mixedURL.appendingPathComponent("marker.txt"))

        OfflineDownloadStore.normalizeContainerName(in: parentURL, to: targetURL)

        let names = try FileManager.default.contentsOfDirectory(atPath: parentURL.path)
        XCTAssertEqual(names, ["jellyboy"])
        XCTAssertEqual(
            try Data(contentsOf: targetURL.appendingPathComponent("marker.txt")),
            Data("ok".utf8)
        )
    }

    @MainActor
    private func makeDownloadEnvironment() throws -> DownloadEnvironment {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JellyfinURLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("jellyboy-dl-tests-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "jellyboy-dl-defaults-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        JellyfinURLProtocolStub.reset()
        addTeardownBlock {
            JellyfinURLProtocolStub.reset()
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: rootURL)
        }

        let downloads = OfflineDownloadStore(rootURL: rootURL, session: session)
        let store = AppStore(
            restoreSession: false,
            downloads: downloads,
            userDefaults: defaults,
            urlSession: session
        )
        store.session = JellyfinSession(
            serverURL: "https://media.example",
            userID: "viewer",
            username: "Viewer",
            accessToken: "token",
            deviceID: "device",
            isDemo: false
        )
        return DownloadEnvironment(store: store, downloads: downloads, rootURL: rootURL)
    }

    @MainActor
    private func waitUntil(
        timeoutIterations: Int = 200,
        condition: () -> Bool
    ) async throws {
        for _ in 0..<timeoutIterations {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("Timed out waiting for download condition")
    }
}

final class KeychainSessionStoreTests: XCTestCase {
    func testKeychainSessionStoreRoundTripUpdateAndClear() throws {
        let store = KeychainSessionStore(
            service: "com.parmesh.jellyboy.tests.\(UUID().uuidString)"
        )
        defer { try? store.clear() }

        XCTAssertNil(try store.load())

        let firstSession = JellyfinSession(
            serverURL: "https://media.example",
            userID: "user-1",
            username: "Alice",
            accessToken: "token-1",
            deviceID: "device-1",
            isDemo: false
        )
        try store.save(firstSession)
        XCTAssertEqual(try store.load(), firstSession)

        let secondSession = JellyfinSession(
            serverURL: "https://media.example/jellyfin",
            userID: "user-2",
            username: "Bob",
            accessToken: "token-2",
            deviceID: "device-2",
            isDemo: false
        )
        try store.save(secondSession)
        XCTAssertEqual(try store.load(), secondSession)

        try store.clear()
        XCTAssertNil(try store.load())

        // Clearing an already-empty keychain entry should succeed cleanly.
        try store.clear()
        XCTAssertNil(try store.load())
    }
}

final class JellyfinClientAuthAndErrorTests: XCTestCase {
    func testAuthenticateSendsSanitizedHeadersAndDecodesSession() async throws {
        let client = makeClient(
            returning:
                #"{"AccessToken":"secret-token","User":{"Id":"user-42","Name":"Jane"}}"#,
            accessToken: nil,
            deviceID: "dev\"ice\\\r\nid"
        )

        let session = try await client.authenticate(username: "jane", password: "pw")

        XCTAssertEqual(session.serverURL, "https://media.example")
        XCTAssertEqual(session.userID, "user-42")
        XCTAssertEqual(session.username, "Jane")
        XCTAssertEqual(session.accessToken, "secret-token")
        XCTAssertEqual(session.deviceID, "dev\"ice\\\r\nid")
        XCTAssertFalse(session.isDemo)

        let request = try XCTUnwrap(JellyfinURLProtocolStub.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/Users/AuthenticateByName")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let authHeader = try XCTUnwrap(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertTrue(authHeader.hasPrefix("MediaBrowser "))
        XCTAssertTrue(authHeader.contains("Client=\"jellyboy\""))
        XCTAssertTrue(authHeader.contains("DeviceId=\"deviceid\""))
        XCTAssertFalse(authHeader.contains("Token="))

        let body = try XCTUnwrap(JellyfinURLProtocolStub.lastRequestBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["Username"] as? String, "jane")
        XCTAssertEqual(json["Pw"] as? String, "pw")
    }

    func testAuthenticateRejectsMissingTokenOrUser() async throws {
        let client = makeClient(
            returning: #"{"AccessToken":"","User":{"Id":"user-42","Name":"Jane"}}"#,
            accessToken: nil
        )

        do {
            _ = try await client.authenticate(username: "jane", password: "pw")
            XCTFail("Expected empty token to fail with JellyfinError.invalidResponse")
        } catch JellyfinError.invalidResponse {
            return
        }
    }

    func testCloseLiveStreamSendsPostWithLiveStreamQuery() async throws {
        let client = makeClient(returning: "")

        try await client.closeLiveStream("stream-xyz")

        let request = try XCTUnwrap(JellyfinURLProtocolStub.lastRequest)
        let components = try XCTUnwrap(URLComponents(url: request.url!, resolvingAgainstBaseURL: false))
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(components.path, "/LiveStreams/Close")
        XCTAssertEqual(
            components.queryItems,
            [URLQueryItem(name: "liveStreamId", value: "stream-xyz")]
        )
    }

    func testImageRequestConstructsURLQueryAndSanitizedAuthHeader() throws {
        let client = makeClient(
            returning: "",
            accessToken: "tok\"en\\\r\n1",
            deviceID: "dev\r\nid"
        )
        let taggedItem = MediaItem(
            id: "item-99",
            name: "Poster Item",
            type: "Movie",
            imageTags: ["Primary": "abc123"]
        )

        let request = try XCTUnwrap(client.imageRequest(for: taggedItem, maxWidth: 640))
        let components = try XCTUnwrap(URLComponents(url: request.url!, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/Items/item-99/Images/Primary")
        XCTAssertEqual(
            components.queryItems,
            [
                URLQueryItem(name: "maxWidth", value: "640"),
                URLQueryItem(name: "quality", value: "82"),
                URLQueryItem(name: "tag", value: "abc123"),
            ]
        )
        let authHeader = try XCTUnwrap(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertTrue(authHeader.contains("DeviceId=\"devid\""))
        XCTAssertTrue(authHeader.contains("Token=\"token1\""))

        let untaggedItem = MediaItem(id: "item-100", name: "No Poster", type: "Movie")
        XCTAssertNil(client.imageRequest(for: untaggedItem))
    }

    func testServerErrorMessageMappingCoversJSONPlainTextAndStatusFallback() async throws {
        let client = makeClient(returning: "")

        JellyfinURLProtocolStub.responseHandler = { _ in
            (500, Data(#"{"Message":"Database unavailable"}"#.utf8))
        }
        do {
            _ = try await client.resolvedServerURL()
            XCTFail("Expected HTTP 500 error")
        } catch JellyfinError.http(let status, let message) {
            XCTAssertEqual(status, 500)
            XCTAssertEqual(message, "Database unavailable")
            XCTAssertEqual(
                JellyfinError.http(status: status, message: message).errorDescription,
                "DATABASE UNAVAILABLE"
            )
        }

        JellyfinURLProtocolStub.responseHandler = { _ in
            (503, Data(#"{"message":"Maintenance window"}"#.utf8))
        }
        do {
            _ = try await client.resolvedServerURL()
            XCTFail("Expected HTTP 503 error")
        } catch JellyfinError.http(let status, let message) {
            XCTAssertEqual(status, 503)
            XCTAssertEqual(message, "Maintenance window")
            XCTAssertEqual(
                JellyfinError.http(status: status, message: message).errorDescription,
                "MAINTENANCE WINDOW"
            )
        }

        JellyfinURLProtocolStub.responseHandler = { _ in
            (502, Data("Bad Gateway".utf8))
        }
        do {
            _ = try await client.resolvedServerURL()
            XCTFail("Expected HTTP 502 error")
        } catch JellyfinError.http(let status, let message) {
            XCTAssertEqual(status, 502)
            XCTAssertNil(message)
            XCTAssertEqual(
                JellyfinError.http(status: status, message: message).errorDescription,
                "SERVER ERROR 502."
            )
        }

        XCTAssertEqual(
            JellyfinError.http(status: 401, message: "Unauthorized").errorDescription,
            "CHECK THE USERNAME OR PASSWORD."
        )
        XCTAssertEqual(
            JellyfinError.http(status: 403, message: "Forbidden").errorDescription,
            "THIS ACCOUNT CAN'T OPEN THAT."
        )
        XCTAssertEqual(
            JellyfinError.network(.cannotFindHost).errorDescription,
            "CAN'T FIND THAT SERVER. CHECK THE ADDRESS OR DNS."
        )
        XCTAssertEqual(
            JellyfinError.network(.cannotConnectToHost).errorDescription,
            "THE SERVER REFUSED THE CONNECTION. CHECK ITS PORT."
        )
        XCTAssertEqual(
            JellyfinError.network(.timedOut).errorDescription,
            "THE SERVER TOOK TOO LONG TO ANSWER."
        )
        XCTAssertEqual(
            JellyfinError.network(.notConnectedToInternet).errorDescription,
            "CHECK THIS DEVICE'S NETWORK CONNECTION."
        )
        XCTAssertEqual(
            JellyfinError.network(.unknown).errorDescription,
            "CAN'T REACH THE SERVER."
        )
    }

    private func makeClient(
        returning response: String,
        accessToken: String? = "token",
        deviceID: String = "device"
    ) -> JellyfinClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [JellyfinURLProtocolStub.self]
        JellyfinURLProtocolStub.reset()
        JellyfinURLProtocolStub.responseData = Data(response.utf8)
        addTeardownBlock { JellyfinURLProtocolStub.reset() }

        return JellyfinClient(
            baseURL: URL(string: "https://media.example")!,
            accessToken: accessToken,
            deviceID: deviceID,
            urlSession: URLSession(configuration: configuration)
        )
    }
}
