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
}
