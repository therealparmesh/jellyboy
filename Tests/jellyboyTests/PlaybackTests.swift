import AVFoundation
import XCTest

@testable import jellyboy

final class PlaybackTests: XCTestCase {
    @MainActor
    func testOfflinePlaybackCanStopDuringPreparationAndStartAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = OfflineDownloadStore(rootURL: directory)
        let source = try JSONDecoder().decode(
            PlaybackMediaSource.self, from: Data(#"{"Id":"fixture","Container":"mp4"}"#.utf8)
        )
        let download = OfflineDownload(
            id: UUID(), item: MediaItem(id: "fixture", name: "Fixture", type: "Movie"),
            quality: .maximum, source: source, engine: .native,
            selectedAudioIndex: nil, selectedSubtitleIndex: nil,
            mediaFilename: "media.mp4", subtitleFilename: nil, posterFilename: nil,
            byteCount: 0, createdAt: .now
        )
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "audio-tracks", withExtension: "mp4"))
        try FileManager.default.createDirectory(
            at: download.directoryURL(in: directory), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture, to: store.mediaURL(for: download))
        let coordinator = PlaybackCoordinator()
        defer { coordinator.stop() }

        coordinator.load(download: download, store: store)
        coordinator.stop()
        // Allow any queued async installation (iOS playbackQueue -> MainActor)
        // and observer callbacks from the cancelled load to drain before asserting.
        try await Task.sleep(for: .milliseconds(100))
        await Task.yield()
        XCTAssertNil(coordinator.avPlayer)
        XCTAssertEqual(coordinator.state, .idle)

        coordinator.load(download: download, store: store)
        for _ in 0..<200 where coordinator.state == .loading {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(coordinator.state, .ready)
        XCTAssertEqual(coordinator.activeEngine, .native)
        XCTAssertNotNil(coordinator.avPlayer)
        coordinator.stop()
        XCTAssertNil(coordinator.avPlayer)
        XCTAssertEqual(coordinator.state, .idle)
    }

    @MainActor
    func testPlaybackPreservesResumePositionAcrossStartupAndRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = OfflineDownloadStore(rootURL: directory)
        let source = try JSONDecoder().decode(
            PlaybackMediaSource.self, from: Data(#"{"Id":"fixture","Container":"mp4"}"#.utf8)
        )
        let item = MediaItem(
            id: "fixture",
            name: "Fixture",
            type: "Movie",
            userData: MediaUserData(playedPercentage: 50, playbackPositionTicks: 300_000_000)
        )
        let download = OfflineDownload(
            id: UUID(), item: item,
            quality: .maximum, source: source, engine: .native,
            selectedAudioIndex: nil, selectedSubtitleIndex: nil,
            mediaFilename: "media.mp4", subtitleFilename: nil, posterFilename: nil,
            byteCount: 0, createdAt: .now
        )
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "audio-tracks", withExtension: "mp4"))
        try FileManager.default.createDirectory(
            at: download.directoryURL(in: directory), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture, to: store.mediaURL(for: download))
        let coordinator = PlaybackCoordinator()
        defer { coordinator.stop() }

        coordinator.load(download: download, store: store)
        // startProgressUpdates() runs refreshElapsedPosition() immediately while AVPlayer is at 0s.
        XCTAssertEqual(coordinator.elapsedSeconds, 30, accuracy: 0.01)

        coordinator.skip(seconds: 15)
        XCTAssertEqual(coordinator.elapsedSeconds, 45, accuracy: 0.01)

        coordinator.retry()
        XCTAssertEqual(coordinator.elapsedSeconds, 45, accuracy: 0.01)
    }

    @MainActor
    func testPlaybackFallbackPreservesPositionAndTearsDownNativePlayer() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = OfflineDownloadStore(rootURL: directory)
        let source = try JSONDecoder().decode(
            PlaybackMediaSource.self, from: Data(#"{"Id":"missing","Container":"mp4"}"#.utf8)
        )
        let item = MediaItem(
            id: "missing",
            name: "Missing",
            type: "Movie",
            userData: MediaUserData(playedPercentage: 50, playbackPositionTicks: 420_000_000)
        )
        let download = OfflineDownload(
            id: UUID(), item: item,
            quality: .maximum, source: source, engine: .native,
            selectedAudioIndex: nil, selectedSubtitleIndex: nil,
            mediaFilename: "does-not-exist.mp4", subtitleFilename: nil, posterFilename: nil,
            byteCount: 0, createdAt: .now
        )
        let coordinator = PlaybackCoordinator()
        defer { coordinator.stop() }

        coordinator.load(download: download, store: store)
        for _ in 0..<200 where coordinator.activeEngine == .native && coordinator.state == .loading {
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(coordinator.activeEngine, .vlc)
        XCTAssertNil(coordinator.avPlayer)
        XCTAssertNotNil(coordinator.vlcPlayer)
        XCTAssertEqual(coordinator.elapsedSeconds, 42, accuracy: 0.01)

        // Trigger terminal VLC failure on the missing file and verify full teardown.
        coordinator.vlcPlayer?.play()
        for _ in 0..<200 {
            if case .failed = coordinator.state { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        guard case .failed = coordinator.state else {
            XCTFail("Expected terminal failure state, got \(coordinator.state)")
            return
        }
        XCTAssertNil(coordinator.avPlayer)
        XCTAssertNil(coordinator.vlcPlayer)
        XCTAssertFalse(coordinator.isPlaying)
    }

    func testNativeAudioMatchesDuplicateLanguagesAndThreeLetterLanguageCodes() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "audio-tracks", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let loadedGroup = try await asset.loadMediaSelectionGroup(for: .audible)
        let group = try XCTUnwrap(loadedGroup)
        let streams = try JSONDecoder().decode(
            [PlaybackMediaStream].self,
            from: Data(
                #"[{"Index":1,"Type":"Audio","Language":"eng","Title":"Main"},{"Index":2,"Type":"Audio","Language":"eng","Title":"Commentary"},{"Index":3,"Type":"Audio","Language":"fra"}]"#
                    .utf8
            )
        )

        XCTAssertEqual(group.options.count, 3)
        let commentary = try XCTUnwrap(nativeTrackOption(for: streams[1], in: group, streams: streams))
        XCTAssertEqual(commentary, group.options[1])
        XCTAssertNotEqual(commentary, group.defaultOption)

        let french = try XCTUnwrap(nativeTrackOption(for: streams[2], in: group, streams: [streams[2]]))
        XCTAssertEqual(french.locale?.language.languageCode?.identifier, "fr")
        XCTAssertNil(nativeTrackOption(for: streams[1], in: group, streams: [streams[1]]))
    }

    func testNativeTrackOptionMatchesByTitleAndDisplayTitleCaseInsensitively() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "audio-tracks", withExtension: "mp4"))
        let asset = AVURLAsset(url: url)
        let loadedGroup = try await asset.loadMediaSelectionGroup(for: .audible)
        let group = try XCTUnwrap(loadedGroup)
        let uniqueOptions = group.options.filter { candidate in
            group.options.filter { $0.displayName.lowercased() == candidate.displayName.lowercased() }.count == 1
        }
        let targetOption = try XCTUnwrap(uniqueOptions.first)
        let targetName = targetOption.displayName

        let byTitle = try JSONDecoder().decode(
            PlaybackMediaStream.self,
            from: Data(#"{"Index":9,"Type":"Audio","Title":"\#(targetName.uppercased())"}"#.utf8)
        )
        XCTAssertEqual(nativeTrackOption(for: byTitle, in: group, streams: [byTitle]), targetOption)

        let byDisplayTitle = try JSONDecoder().decode(
            PlaybackMediaStream.self,
            from: Data(#"{"Index":10,"Type":"Audio","DisplayTitle":"\#(targetName.lowercased())"}"#.utf8)
        )
        XCTAssertEqual(
            nativeTrackOption(for: byDisplayTitle, in: group, streams: [byDisplayTitle]),
            targetOption
        )

        let unmatched = try JSONDecoder().decode(
            PlaybackMediaStream.self,
            from: Data(#"{"Index":11,"Type":"Audio","Title":"Nonexistent Track"}"#.utf8)
        )
        XCTAssertNil(nativeTrackOption(for: unmatched, in: group, streams: [unmatched]))
    }
}
