import AVFoundation
import Foundation
import Observation
@preconcurrency import VLCKit

#if os(iOS)
    import MediaPlayer
#endif

@MainActor
@Observable
final class PlaybackCoordinator: NSObject, @preconcurrency VLCMediaPlayerDelegate {
    enum State: Equatable {
        case idle, loading, ready
        case failed(String)
    }

    private enum Reload { case server, local }
    private static let playbackQueue = DispatchQueue(label: "com.parmesh.jellyboy.playback", qos: .userInitiated)

    var state: State = .idle
    var plan: PlaybackPlan?
    var quality: PlaybackQuality = .maximum
    var selectedAudioIndex: Int?
    var selectedSubtitleIndex: Int?
    var speed: Float = 1
    var isPlaying = false
    private(set) var elapsedSeconds: Double = 0
    private(set) var offlineQualityTitle: String?
    private(set) var avPlayer: AVPlayer?
    private(set) var vlcGeneration = 0

    @ObservationIgnored private(set) var vlcPlayer: VLCMediaPlayer?
    @ObservationIgnored private var item: MediaItem?
    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var loadID = UUID()
    @ObservationIgnored private var installationID = UUID()
    @ObservationIgnored private var pendingVLCPosition: Double?
    @ObservationIgnored private var offlineSubtitleURL: URL?
    @ObservationIgnored private var progressTask: Task<Void, Never>?
    @ObservationIgnored private var playerItemStatusObservation: NSKeyValueObservation?
    @ObservationIgnored private var playbackReadinessTask: Task<Void, Never>?
    @ObservationIgnored private var playbackEndedTask: Task<Void, Never>?
    @ObservationIgnored private var playbackFailedTask: Task<Void, Never>?
    @ObservationIgnored private var reportTask: Task<Void, Never>?
    @ObservationIgnored private var usedServerFallback = false
    private var installedEngine: PlaybackEngine?
    @ObservationIgnored private var pendingReload: Reload?
    @ObservationIgnored private var didReportPlaybackStart = false
    @ObservationIgnored private var lastReportedSeconds: Double = 0
    private var engineOverride: PlaybackEngine?
    #if os(iOS)
        @ObservationIgnored private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    #endif

    var activeEngine: PlaybackEngine? {
        installedEngine ?? targetEngine
    }

    private var targetEngine: PlaybackEngine? {
        if let engineOverride { return engineOverride }
        if selectedSubtitle?.isExternal == true, plan?.method == .directPlay {
            return .vlc
        }
        return plan?.engine
    }

    var audioStreams: [PlaybackMediaStream] { plan?.source.audioStreams ?? [] }
    var subtitleStreams: [PlaybackMediaStream] { plan?.source.subtitleStreams ?? [] }

    var selectedAudio: PlaybackMediaStream? {
        audioStreams.first { $0.index == selectedAudioIndex }
    }

    var selectedSubtitle: PlaybackMediaStream? {
        subtitleStreams.first { $0.index == selectedSubtitleIndex }
    }

    var methodLabel: String {
        guard let plan, let activeEngine else { return "PREPARING" }
        #if os(iOS)
            if avPlayer?.isExternalPlaybackActive == true { return "AIRPLAY // AV" }
        #endif
        let livePrefix = isLive ? "LIVE " : ""
        return "\(livePrefix)\(plan.method.rawValue) // \(activeEngine.rawValue)"
    }

    var isOffline: Bool { plan?.method == .offline }
    var isLive: Bool { item?.isLiveChannel == true }
    var qualityTitle: String { offlineQualityTitle ?? quality.title }

    func load(item: MediaItem, store: AppStore) async {
        pendingReload = nil
        self.item = item
        self.store = store
        selectedAudioIndex = nil
        selectedSubtitleIndex = nil
        offlineQualityTitle = nil
        offlineSubtitleURL = nil
        usedServerFallback = false
        engineOverride = nil
        await reload(preservingPosition: false)
    }

    func load(download: OfflineDownload, store: OfflineDownloadStore) {
        pendingReload = nil
        item = download.item
        self.store = nil
        quality = .maximum
        offlineQualityTitle = download.quality.title
        selectedAudioIndex = download.selectedAudioIndex
        selectedSubtitleIndex = download.selectedSubtitleIndex
        offlineSubtitleURL = store.subtitleURL(for: download)
        engineOverride = nil
        let localPlan = PlaybackPlan(
            url: store.mediaURL(for: download),
            source: download.source,
            engine: download.engine,
            method: .offline,
            playSessionID: nil
        )
        plan = localPlan
        state = .loading
        install(localPlan, position: resumePositionSeconds)
    }

    func selectQuality(_ quality: PlaybackQuality) {
        guard quality != self.quality else { return }
        self.quality = quality
        usedServerFallback = false
        requestReload(.server)
    }

    func selectAudio(_ stream: PlaybackMediaStream) {
        guard selectedAudioIndex != stream.index else { return }
        selectedAudioIndex = stream.index
        usedServerFallback = false

        if plan?.method == .transcode || plan?.method == .directStream {
            requestReload(.server)
        } else if isPlaying {
            applyLocalTrackSelection()
        }
    }

    func selectSubtitle(_ stream: PlaybackMediaStream?) {
        guard selectedSubtitleIndex != stream?.index else { return }
        let previousWasExternal = selectedSubtitle?.isExternal == true
        selectedSubtitleIndex = stream?.index
        usedServerFallback = false
        let nextIsExternal = stream?.isExternal == true

        if plan?.method == .transcode || plan?.method == .directStream {
            requestReload(.server)
        } else if previousWasExternal || nextIsExternal || activeEngine != plan?.engine {
            requestReload(.local)
        } else if isPlaying {
            applyLocalTrackSelection()
        }
    }

    func setSpeed(_ speed: Float) {
        self.speed = speed
        avPlayer?.defaultRate = speed
        if avPlayer?.timeControlStatus == .playing {
            avPlayer?.rate = speed
        }
        if isPlaying { vlcPlayer?.rate = speed }
        updateSystemPlaybackInfo()
    }

    func togglePlayPause() {
        if isPlaying {
            pausePlayback()
        } else {
            resumePlayback()
        }
    }

    func retry() {
        usedServerFallback = false
        if store != nil {
            Task { await reload(preservingPosition: true) }
        } else {
            restartCurrentPlan(preservingPosition: true)
        }
    }

    private func resumePlayback() {
        if let pendingReload {
            self.pendingReload = nil
            isPlaying = true
            requestReload(pendingReload)
            return
        }
        switch activeEngine {
        case .native:
            guard let avPlayer else { return }
            avPlayer.playImmediately(atRate: speed)
            isPlaying = true
        case .vlc:
            guard let vlcPlayer else { return }
            vlcPlayer.play()
            vlcPlayer.rate = speed
            isPlaying = true
        case nil:
            break
        }
        applyLocalTrackSelection()
        reportPlaybackProgress(force: true)
        updateSystemPlaybackInfo()
    }

    private func pausePlayback() {
        switch activeEngine {
        case .native:
            avPlayer?.pause()
        case .vlc:
            vlcPlayer?.pause()
        case nil:
            break
        }
        isPlaying = false
        reportPlaybackProgress(force: true)
        updateSystemPlaybackInfo()
    }

    func skip(seconds: Double) {
        seek(to: bestKnownPositionSeconds + seconds)
    }

    func attachVLCDrawable(_ drawable: AnyObject) {
        guard let vlcPlayer else { return }
        if vlcPlayer.drawable as AnyObject? !== drawable {
            vlcPlayer.drawable = drawable
            if isPlaying { vlcPlayer.play() }
        }
    }

    func stop() {
        pendingReload = nil
        loadID = UUID()
        finishReportedPlayback()
        closeLiveStreamIfNeeded(plan?.source.liveStreamID)
        stopInstalledPlayback()
        item = nil
        store = nil
        plan = nil
        offlineQualityTitle = nil
        offlineSubtitleURL = nil
        usedServerFallback = false
        engineOverride = nil
        elapsedSeconds = 0
        state = .idle
        #if os(iOS)
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            removeRemoteCommandTargets()
            Self.playbackQueue.async {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        #endif
    }

    func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        guard installedEngine == .vlc, let vlcPlayer, vlcPlayer.state == newState else { return }
        switch newState {
        case .playing, .paused:
            isPlaying = newState == .playing
            if isPlaying {
                vlcPlayer.rate = speed
                if let position = pendingVLCPosition {
                    vlcPlayer.time = VLCTime(number: NSNumber(value: position * 1_000))
                    pendingVLCPosition = nil
                }
                applyVLCTrackSelection()
            }
            reportPlaybackStartedIfNeeded()
            updateSystemPlaybackInfo()
        case .stopping:
            isPlaying = false
            updateSystemPlaybackInfo()
        case .stopped:
            isPlaying = false
            finishReportedPlayback()
            updateSystemPlaybackInfo()
        case .error:
            failPlayback("THE PLAYER COULDN'T DECODE THIS FILE.")
        default:
            break
        }
    }

    func mediaPlayerTrackAdded(_ trackId: String, with trackType: VLCMedia.TrackType) {
        guard installedEngine == .vlc, isPlaying else { return }
        guard trackType == .audio || trackType == .text else { return }
        applyVLCTrackSelection()
    }
}

extension PlaybackCoordinator {
    private func requestReload(_ kind: Reload) {
        guard isPlaying else {
            if pendingReload != .server { pendingReload = kind }
            return
        }
        if kind == .server {
            Task { await reload(preservingPosition: true) }
        } else {
            restartCurrentPlan(preservingPosition: true)
        }
    }

    private func reload(preservingPosition: Bool, allowDirectPlay: Bool = true) async {
        guard let item, let store else { return }
        let session = store.session
        let preservedPosition: Double? =
            preservingPosition && !isLive
            ? (plan == nil && elapsedSeconds == 0 ? resumePositionSeconds : bestKnownPositionSeconds)
            : nil
        finishReportedPlayback()
        stopInstalledPlayback()
        let thisLoadID = UUID()
        loadID = thisLoadID
        state = .loading

        do {
            let nextPlan = try await store.playbackPlan(
                for: item,
                quality: quality,
                audioStreamIndex: selectedAudioIndex,
                subtitleStreamIndex: preservingPosition ? selectedSubtitleIndex ?? -1 : selectedSubtitleIndex,
                allowDirectPlay: allowDirectPlay
            )
            guard loadID == thisLoadID, store.session == session, !Task.isCancelled else {
                if store.session == session, let liveStreamID = nextPlan.source.liveStreamID {
                    await store.closeLiveStream(liveStreamID)
                }
                return
            }

            if plan?.source.liveStreamID != nextPlan.source.liveStreamID {
                closeLiveStreamIfNeeded(plan?.source.liveStreamID)
            }
            engineOverride = nil
            plan = nextPlan
            didReportPlaybackStart = false
            lastReportedSeconds = 0
            if selectedAudioIndex == nil {
                selectedAudioIndex = nextPlan.source.defaultAudioStream?.index
            }
            if !preservingPosition, selectedSubtitleIndex == nil {
                selectedSubtitleIndex = nextPlan.source.defaultSubtitleStream?.index
            }

            let initialPosition = isLive ? 0 : resumePositionSeconds
            install(nextPlan, position: preservedPosition ?? initialPosition)
        } catch is CancellationError {
            return
        } catch {
            guard loadID == thisLoadID, store.session == session else { return }
            closeLiveStreamIfNeeded(plan?.source.liveStreamID)
            state = .failed(
                (error as? LocalizedError)?.errorDescription ?? "PLAYBACK COULDN'T START."
            )
        }
    }

    private func restartCurrentPlan(preservingPosition: Bool) {
        guard let plan else { return }
        let position = preservingPosition && !isLive ? bestKnownPositionSeconds : 0
        install(plan, position: position)
    }

    private func install(_ plan: PlaybackPlan, position: Double) {
        let nextEngine = targetEngine ?? plan.engine
        stopInstalledPlayback()
        elapsedSeconds = max(position, 0)
        state = .loading
        #if os(iOS)
            let thisInstallationID = installationID
            Self.playbackQueue.async { [weak self] in
                let audioSession = AVAudioSession.sharedInstance()
                try? audioSession.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo, options: [])
                try? audioSession.setActive(true)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.installationID == thisInstallationID else { return }
                    self.startPlayback(plan, engine: nextEngine, position: position)
                }
            }
        #else
            startPlayback(plan, engine: nextEngine, position: position)
        #endif
    }

    private func startPlayback(_ plan: PlaybackPlan, engine: PlaybackEngine, position: Double) {
        switch engine {
        case .native:
            let asset = AVURLAsset(
                url: plan.url,
                options: plan.source.requiredHTTPHeaders.map {
                    ["AVURLAssetHTTPHeaderFieldsKey": $0]
                }
            )
            let playerItem = AVPlayerItem(asset: asset)
            let player = AVPlayer(playerItem: playerItem)
            player.allowsExternalPlayback = true
            #if os(iOS)
                player.usesExternalPlaybackWhileExternalScreenIsActive = true
            #endif
            player.defaultRate = speed
            avPlayer = player
            installedEngine = .native
            if position > 0 {
                player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
            }
            player.playImmediately(atRate: speed)
            Task { await applyNativeTrackSelection() }
            observeNativePlayerItem(playerItem)

        case .vlc:
            guard let media = VLCMedia(url: plan.url) else {
                state = .failed("THE PLAYER COULDN'T OPEN THIS FILE.")
                closeLiveStreamIfNeeded(plan.source.liveStreamID)
                return
            }
            let player = VLCMediaPlayer()
            player.delegate = self
            player.timeChangeUpdateInterval = 0.5
            vlcPlayer = player
            installedEngine = .vlc
            vlcGeneration &+= 1
            media.addOption(":no-video-title-show")
            media.addOption(":avcodec-hw=videotoolbox")
            pendingVLCPosition = position > 0 ? position : nil
            if let headerFields = plan.source.requiredHTTPHeaders {
                if let userAgent = headerFields["User-Agent"] {
                    media.addOption(":http-user-agent=\(userAgent)")
                }
                if let referer = headerFields["Referer"] {
                    media.addOption(":http-referrer=\(referer)")
                }
            }
            player.media = media
            if let subtitleURL = externalSubtitleURL {
                _ = player.addPlaybackSlave(subtitleURL, type: .subtitle, enforce: true)
            }
            state = .ready
        }
        isPlaying = true
        startProgressUpdates()
        installRemoteCommandTargetsIfNeeded()
        updateSystemPlaybackInfo()
    }

    private var externalSubtitleURL: URL? {
        if let offlineSubtitleURL { return offlineSubtitleURL }
        guard let sub = selectedSubtitle, sub.isExternal, let deliveryURL = sub.deliveryURL else { return nil }
        return store?.playbackAssetURL(from: deliveryURL)
    }

    private var resumePositionSeconds: Double { Double(item?.resumeTicks ?? 0) / 10_000_000 }

    private var playerPositionSeconds: Double? {
        switch installedEngine {
        case .native:
            guard let seconds = avPlayer?.currentTime().seconds, seconds.isFinite else { return nil }
            return max(seconds, 0)
        case .vlc:
            guard pendingVLCPosition == nil, let vlcPlayer else { return nil }
            return max(Double(vlcPlayer.time.intValue) / 1_000, 0)
        case nil:
            return nil
        }
    }

    private var bestKnownPositionSeconds: Double {
        if let position = playerPositionSeconds, position > 0 { return position }
        return max(elapsedSeconds, 0)
    }

    private func refreshElapsedPosition() {
        guard let position = playerPositionSeconds else { return }
        if position > 0 || elapsedSeconds == 0 { elapsedSeconds = position }
    }

    private func applyLocalTrackSelection() {
        switch activeEngine {
        case .native:
            Task { await applyNativeTrackSelection() }
        case .vlc:
            applyVLCTrackSelection()
        case nil:
            break
        }
    }

    private func applyVLCTrackSelection() {
        guard let vlcPlayer else { return }
        if let selectedAudioIndex,
            let streamIndex = audioStreams.firstIndex(where: { $0.index == selectedAudioIndex }),
            vlcPlayer.audioTracks.indices.contains(streamIndex),
            !vlcPlayer.audioTracks[streamIndex].isSelectedExclusively
        {
            vlcPlayer.audioTracks[streamIndex].isSelectedExclusively = true
        }

        guard offlineSubtitleURL == nil, selectedSubtitle?.isExternal != true else { return }
        guard let selectedSubtitleIndex else {
            if vlcPlayer.textTracks.contains(where: \.isSelected) { vlcPlayer.deselectAllTextTracks() }
            return
        }
        if let streamIndex = subtitleStreams.filter({ !$0.isExternal }).firstIndex(where: {
            $0.index == selectedSubtitleIndex
        }),
            vlcPlayer.textTracks.indices.contains(streamIndex),
            !vlcPlayer.textTracks[streamIndex].isSelectedExclusively
        {
            vlcPlayer.textTracks[streamIndex].isSelectedExclusively = true
        }
    }

    private func applyNativeTrackSelection() async {
        guard let playerItem = avPlayer?.currentItem else { return }

        if let audioGroup = try? await playerItem.asset.loadMediaSelectionGroup(for: .audible),
            let selectedAudio,
            let option = nativeTrackOption(for: selectedAudio, in: audioGroup, streams: audioStreams)
        {
            playerItem.select(option, in: audioGroup)
        }

        if let subtitleGroup = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible) {
            if let selectedSubtitle, !selectedSubtitle.isExternal {
                if let option = nativeTrackOption(
                    for: selectedSubtitle, in: subtitleGroup,
                    streams: subtitleStreams.filter { !$0.isExternal }
                ) {
                    playerItem.select(option, in: subtitleGroup)
                }
            } else {
                playerItem.select(nil, in: subtitleGroup)
            }
        }
    }

}

extension PlaybackCoordinator {
    private func startProgressUpdates() {
        refreshElapsedPosition()
        progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                self.refreshElapsedPosition()
                self.reportPlaybackProgress()
                self.updateSystemPlaybackInfo()
            }
        }
    }

    private func observeNativePlayerItem(_ playerItem: AVPlayerItem) {
        playerItemStatusObservation = playerItem.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self, weak item] in
                guard let self, let item, self.avPlayer?.currentItem === item else { return }
                self.handleNativeItemStatusChange(item)
            }
        }
        playbackReadinessTask = Task { @MainActor [weak self, weak playerItem] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled, let self, let playerItem, self.avPlayer?.currentItem === playerItem else { return }
            guard playerItem.status == .unknown else { return }
            self.failPlayback(
                self.isLive
                    ? "THIS CHANNEL DIDN'T SEND PLAYABLE VIDEO. TRY ANOTHER CHANNEL."
                    : "THE STREAM TOOK TOO LONG TO START. TRY AGAIN."
            )
        }
        playbackEndedTask = Task { @MainActor [weak self, weak playerItem] in
            guard let playerItem else { return }
            for await _ in NotificationCenter.default.notifications(
                named: .AVPlayerItemDidPlayToEndTime, object: playerItem
            ) {
                guard let self, self.avPlayer?.currentItem === playerItem else { return }
                self.refreshElapsedPosition()
                self.isPlaying = false
                self.finishReportedPlayback()
                self.updateSystemPlaybackInfo()
                return
            }
        }
        playbackFailedTask = Task { @MainActor [weak self, weak playerItem] in
            guard let playerItem else { return }
            for await note in NotificationCenter.default.notifications(
                named: .AVPlayerItemFailedToPlayToEndTime, object: playerItem
            ) {
                guard let self, self.avPlayer?.currentItem === playerItem else { return }
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                self.failPlayback(error?.localizedDescription ?? "PLAYBACK WAS INTERRUPTED.")
                return
            }
        }
    }

    private func handleNativeItemStatusChange(_ playerItem: AVPlayerItem) {
        switch playerItem.status {
        case .readyToPlay:
            playbackReadinessTask?.cancel()
            playbackReadinessTask = nil
            state = .ready
            reportPlaybackStartedIfNeeded()
        case .failed:
            failPlayback(playerItem.error?.localizedDescription ?? "THE PLAYER COULDN'T OPEN THIS STREAM.")
        case .unknown:
            break
        @unknown default:
            failPlayback("THE PLAYER RETURNED AN UNKNOWN STREAM STATE.")
        }
    }

    private func cancelNativeObservers() {
        playerItemStatusObservation?.invalidate()
        playerItemStatusObservation = nil
        playbackReadinessTask?.cancel()
        playbackReadinessTask = nil
        playbackEndedTask?.cancel()
        playbackEndedTask = nil
        playbackFailedTask?.cancel()
        playbackFailedTask = nil
    }

    private func stopInstalledPlayback() {
        installationID = UUID()
        progressTask?.cancel()
        progressTask = nil
        cancelNativeObservers()
        avPlayer?.pause()
        avPlayer = nil
        installedEngine = nil
        pendingVLCPosition = nil
        isPlaying = false

        guard let player = vlcPlayer else { return }
        vlcPlayer = nil
        player.delegate = nil
        player.drawable = nil
        Self.playbackQueue.async {
            player.stop()
            player.media = nil
        }
    }

    private func failPlayback(_ message: String) {
        if installedEngine == .native, engineOverride == nil, plan != nil {
            engineOverride = .vlc
            restartCurrentPlan(preservingPosition: true)
            return
        }
        if plan?.method == .directPlay, store != nil, !usedServerFallback {
            usedServerFallback = true
            cancelNativeObservers()
            state = .loading
            Task { await reload(preservingPosition: true, allowDirectPlay: false) }
            return
        }
        finishReportedPlayback(failed: true)
        stopInstalledPlayback()
        state = .failed(message.uppercased())
        closeLiveStreamIfNeeded(plan?.source.liveStreamID)
        updateSystemPlaybackInfo()
    }

    private func updateSystemPlaybackInfo() {
        #if os(iOS)
            guard let item, state != .idle else { return }
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: item.name,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsedSeconds,
                MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0,
                MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
            ]
            if let seriesName = item.seriesName, !seriesName.isEmpty {
                info[MPMediaItemPropertyAlbumTitle] = seriesName
            }
            if let ticks = item.runTimeTicks, ticks > 0 {
                info[MPMediaItemPropertyPlaybackDuration] = Double(ticks) / 10_000_000
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info

            let commands = MPRemoteCommandCenter.shared()
            commands.skipBackwardCommand.isEnabled = !isLive
            commands.skipForwardCommand.isEnabled = !isLive
            commands.changePlaybackPositionCommand.isEnabled = !isLive
        #endif
    }

    private func installRemoteCommandTargetsIfNeeded() {
        #if os(iOS)
            guard remoteCommandTargets.isEmpty else { return }
            let commands = MPRemoteCommandCenter.shared()
            commands.skipBackwardCommand.preferredIntervals = [10]
            commands.skipForwardCommand.preferredIntervals = [10]

            addRemoteTarget(to: commands.playCommand) { coordinator, _ in
                coordinator.resumePlayback()
            }
            addRemoteTarget(to: commands.pauseCommand) { coordinator, _ in
                coordinator.pausePlayback()
            }
            addRemoteTarget(to: commands.togglePlayPauseCommand) { coordinator, _ in
                coordinator.togglePlayPause()
            }
            addRemoteTarget(to: commands.skipBackwardCommand) { coordinator, event in
                let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
                coordinator.skip(seconds: -interval)
            }
            addRemoteTarget(to: commands.skipForwardCommand) { coordinator, event in
                let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
                coordinator.skip(seconds: interval)
            }
            addRemoteTarget(to: commands.changePlaybackPositionCommand) { coordinator, event in
                guard let event = event as? MPChangePlaybackPositionCommandEvent else { return }
                coordinator.seek(to: event.positionTime)
            }
        #endif
    }

    #if os(iOS)
        private func addRemoteTarget(
            to command: MPRemoteCommand,
            action: @escaping @MainActor (PlaybackCoordinator, MPRemoteCommandEvent) -> Void
        ) {
            let target = command.addTarget { [weak self] event in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    action(self, event)
                }
                return .success
            }
            remoteCommandTargets.append((command, target))
        }

        private func removeRemoteCommandTargets() {
            for (command, target) in remoteCommandTargets { command.removeTarget(target) }
            remoteCommandTargets.removeAll()
        }
    #endif

    private func seek(to seconds: Double) {
        let target = max(seconds, 0)
        switch activeEngine {
        case .native:
            avPlayer?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        case .vlc:
            if vlcPlayer?.state == .playing {
                vlcPlayer?.time = VLCTime(number: NSNumber(value: target * 1_000))
            } else {
                pendingVLCPosition = target
            }
        case nil:
            break
        }
        elapsedSeconds = target
        reportPlaybackProgress(force: true, readsPlayerPosition: false)
        updateSystemPlaybackInfo()
    }

    private func reportPlaybackStartedIfNeeded() {
        guard !didReportPlaybackStart, let report = progressReport() else { return }
        didReportPlaybackStart = true
        lastReportedSeconds = max(elapsedSeconds, 0)
        enqueuePlaybackReport { await $0.reportPlaybackStarted(report) }
    }

    private func reportPlaybackProgress(force: Bool = false, readsPlayerPosition: Bool = true) {
        guard didReportPlaybackStart else { return }
        if force, readsPlayerPosition { refreshElapsedPosition() }
        let position = max(elapsedSeconds, 0)
        guard force || abs(position - lastReportedSeconds) >= 10 else { return }
        guard let report = progressReport() else { return }
        lastReportedSeconds = position
        enqueuePlaybackReport { await $0.reportPlaybackProgress(report) }
    }

    private func finishReportedPlayback(failed: Bool = false) {
        refreshElapsedPosition()
        guard didReportPlaybackStart, let report = stopReport(failed: failed) else { return }
        didReportPlaybackStart = false
        enqueuePlaybackReport { await $0.reportPlaybackStopped(report) }
    }

    private func progressReport() -> PlaybackProgressReport? {
        guard let item, let plan, let playMethod = plan.method.serverValue, store != nil else {
            return nil
        }
        return PlaybackProgressReport(
            itemID: item.id,
            mediaSourceID: plan.source.id,
            audioStreamIndex: selectedAudioIndex,
            subtitleStreamIndex: selectedSubtitleIndex,
            positionTicks: positionTicks,
            isPaused: !isPlaying,
            canSeek: !isLive,
            playMethod: playMethod,
            liveStreamID: plan.source.liveStreamID,
            playSessionID: plan.playSessionID
        )
    }

    private func stopReport(failed: Bool) -> PlaybackStopReport? {
        guard let item, let plan, plan.method.serverValue != nil, store != nil else { return nil }
        return PlaybackStopReport(
            itemID: item.id,
            mediaSourceID: plan.source.id,
            positionTicks: positionTicks,
            liveStreamID: plan.source.liveStreamID,
            playSessionID: plan.playSessionID,
            failed: failed
        )
    }

    private var positionTicks: Int64 { Int64((max(elapsedSeconds, 0) * 10_000_000).rounded()) }

    private func enqueuePlaybackReport(_ operation: @escaping @MainActor (AppStore) async -> Void) {
        guard let store, let session = store.session else { return }
        let previous = reportTask
        reportTask = Task { @MainActor in
            await previous?.value
            guard store.session == session else { return }
            await operation(store)
        }
    }

    private func closeLiveStreamIfNeeded(_ liveStreamID: String?) {
        guard let liveStreamID, let store, let session = store.session else { return }
        Task {
            guard store.session == session else { return }
            await store.closeLiveStream(liveStreamID)
        }
    }
}
