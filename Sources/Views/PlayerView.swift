import SwiftUI

struct PlayerView: View {
    let item: MediaItem
    let store: AppStore
    var offlineDownload: OfflineDownload? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(GameBoyTheme.self) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator = PlaybackCoordinator()
    @State private var activeSelector: PlayerSelectorKind?
    @State private var controlsVisible = false
    @State private var fillsScreen = false
    @State private var lastInteraction = ContinuousClock.now
    @State private var showsAirPlayPicker = false
    @GestureState private var isInteracting = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if store.isDemo {
                demoPlayer
            } else {
                playbackSurface
                    .allowsHitTesting(false)
            }

            Button {
                lastInteraction = .now
                controlsVisible.toggle()
            } label: {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .ignoresSafeArea()
            .accessibilityLabel(chromeVisible ? "Hide playback controls" : "Show playback controls")
            .accessibilityIdentifier("player.controls")
            .accessibilityHidden(voiceOverEnabled || item.isAudio || activeSelector != nil)

            if case .failed(let message) = coordinator.state {
                errorPanel(message)
            }

            playerChrome
                .opacity(chromeVisible ? 1 : 0)
                .allowsHitTesting(chromeVisible && activeSelector == nil)
                .accessibilityHidden(!chromeVisible || activeSelector != nil)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: chromeVisible)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isInteracting) { _, state, _ in state = true }
                        .onEnded { _ in lastInteraction = .now }
                )

            if let activeSelector {
                PixelChoiceMenu(
                    title: activeSelector.rawValue,
                    options: activeSelector.options(for: coordinator),
                    onSelect: {
                        activeSelector.select($0, coordinator: coordinator)
                        self.activeSelector = nil
                    },
                    onDismiss: { self.activeSelector = nil }
                )
            }
        }
        .preferredColorScheme(.dark)
        #if os(iOS)
            .statusBarHidden(!chromeVisible)
            .persistentSystemOverlays(chromeVisible ? .visible : .hidden)
        #elseif os(macOS)
            .onContinuousHover { phase in
                if case .active = phase {
                    controlsVisible = true
                    lastInteraction = .now
                }
            }
        #endif
        .task(id: offlineDownload?.id.uuidString ?? item.id) {
            guard !store.isDemo else { return }
            if let offlineDownload {
                coordinator.load(download: offlineDownload, store: store.downloads)
            } else {
                await coordinator.load(item: item, store: store)
            }
        }
        .task(id: hideControlsDeadline) {
            guard let deadline = hideControlsDeadline else { return }
            do {
                try await ContinuousClock().sleep(until: deadline)
                controlsVisible = false
            } catch {}
        }
        .onChange(of: activeSelector) { _, _ in lastInteraction = .now }
        .onChange(of: showsAirPlayPicker) { _, _ in lastInteraction = .now }
        .onChange(of: coordinator.activeEngine) { _, engine in
            if engine != .native {
                showsAirPlayPicker = false
            }
        }
        .onChange(of: coordinator.isPlaying) { _, _ in lastInteraction = .now }
        .onChange(of: scenePhase) { _, _ in lastInteraction = .now }
        .onDisappear {
            coordinator.stop()
        }
    }

    private var chromeVisible: Bool {
        controlsVisible || item.isAudio || voiceOverEnabled || activeSelector != nil || showsAirPlayPicker
            || (!store.isDemo && (coordinator.state != .ready || !coordinator.isPlaying))
    }

    private var hideControlsDeadline: ContinuousClock.Instant? {
        guard controlsVisible, !item.isAudio, !voiceOverEnabled, !isInteracting, activeSelector == nil,
            !showsAirPlayPicker, scenePhase == .active,
            store.isDemo || (coordinator.state == .ready && coordinator.isPlaying)
        else { return nil }
        return lastInteraction.advanced(by: .seconds(4))
    }

    @ViewBuilder
    private var playbackSurface: some View {
        switch coordinator.state {
        case .idle, .loading:
            Text("...")
                .font(.pixel(.title))
                .foregroundStyle(.white)
                .accessibilityLabel("Loading player")

        case .ready:
            switch coordinator.activeEngine {
            case .native:
                if let player = coordinator.avPlayer {
                    NativePlayerSurface(player: player, fillsScreen: fillsScreen)
                        .ignoresSafeArea()
                }
            case .vlc:
                VLCPlayerSurface(
                    coordinator: coordinator,
                    playerGeneration: coordinator.vlcGeneration,
                    fillsScreen: fillsScreen
                )
                .ignoresSafeArea()
            case nil:
                EmptyView()
            }

        case .failed:
            EmptyView()
        }
    }

    private var playerChrome: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 16) {
                topBar
                Spacer(minLength: 0)
                bottomControls
            }
            ScrollView {
                VStack(spacing: 16) {
                    topBar
                    bottomControls
                }
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private var bottomControls: some View {
        if store.isDemo {
            demoControls
        } else if coordinator.state == .ready {
            liveControls
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name.uppercased())
                    .font(.pixel(.callout))
                    .lineLimit(1)
                Text(store.isDemo ? "SAMPLE // PREVIEW" : coordinator.methodLabel)
                    .font(.pixel(.caption2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
            .background(theme.panel)
            .overlay { PixelFrame() }
            .layoutPriority(-1)

            Spacer(minLength: 0)

            #if os(iOS)
                if !store.isDemo, coordinator.activeEngine == .native {
                    AirPlayRouteButton(color: theme.ink, isPresented: $showsAirPlayPicker)
                        .frame(width: 46, height: 50)
                        .background(theme.panel)
                        .overlay { PixelFrame() }
                        .accessibilityLabel("AirPlay")
                }
            #endif

            if !item.isAudio {
                Button {
                    fillsScreen.toggle()
                    lastInteraction = .now
                } label: {
                    Image(
                        systemName: fillsScreen
                            ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                    )
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 46, height: 50)
                    .foregroundStyle(theme.ink)
                    .background(theme.panel)
                    .overlay { PixelFrame() }
                }
                .buttonStyle(.plain)
                .keyboardShortcut(activeSelector == nil ? KeyboardShortcut("f", modifiers: []) : nil)
                .accessibilityLabel(fillsScreen ? "Fit to screen" : "Fill screen")
                .accessibilityHint(
                    fillsScreen
                        ? "Show the entire picture with black bars" : "Zoom to fill the screen; edges may be cropped"
                )
                .accessibilityIdentifier("player.fullscreen")
            }

            Button {
                dismiss()
            } label: {
                Text("×")
                    .font(.pixel(.title))
                    .frame(width: 46, height: 50)
                    .foregroundStyle(theme.ink)
                    .background(theme.panel)
                    .overlay { PixelFrame() }
            }
            .buttonStyle(.plain)
            .keyboardShortcut(activeSelector == nil ? .cancelAction : nil)
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("player.close")
        }
    }

    private var liveControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                if !coordinator.isLive {
                    playerButton("−10", accessibilityLabel: "Back 10 seconds") {
                        coordinator.skip(seconds: -10)
                    }
                }
                playerButton(coordinator.isPlaying ? "PAUSE" : "PLAY") {
                    coordinator.togglePlayPause()
                }
                .keyboardShortcut(activeSelector == nil ? KeyboardShortcut(.space, modifiers: []) : nil)
                if !coordinator.isLive {
                    playerButton("+10", accessibilityLabel: "Forward 10 seconds") {
                        coordinator.skip(seconds: 10)
                    }
                }
            }

            PlayerSelectorControls(coordinator: coordinator) {
                activeSelector = $0
            }

            if coordinator.plan?.method == .transcode {
                Text("SERVER TRANSCODING ACTIVE")
                    .font(.pixel(.caption2))
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(theme.panel)
                    .overlay { PixelFrame() }
            }
        }
    }

    private func playerButton(
        _ title: String,
        accessibilityLabel: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            controlsVisible = true
            lastInteraction = .now
            action()
        } label: {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(PixelOutlineButtonStyle())
        .accessibilityLabel(accessibilityLabel ?? title)
    }

    private func errorPanel(_ message: String) -> some View {
        VStack(spacing: 18) {
            Text(message)
                .font(.pixel(.callout))
                .multilineTextAlignment(.center)
            Button("TRY AGAIN") { coordinator.retry() }
                .buttonStyle(PixelButtonStyle(fillsWidth: false))
        }
        .foregroundStyle(theme.ink)
        .padding(24)
        .background(theme.panel)
        .overlay { PixelFrame() }
        .padding(24)
    }

    private var demoPlayer: some View {
        VStack(spacing: 22) {
            JellyboyMark()
                .frame(width: 96, height: 96)
            Text("SAMPLE PLAYER")
                .font(.pixel(.title))
            Text("SAMPLE MODE PREVIEWS THE PLAYER WITHOUT VIDEO.")
                .font(.pixel(.callout))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(theme.ink)
        .padding(28)
        .background(theme.panel)
        .overlay { PixelFrame() }
        .padding(28)
    }

    private var demoControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                demoSelector("QUALITY", value: "MAXIMUM")
                demoSelector("AUDIO", value: "ENGLISH")
                demoSelector("SUBTITLES", value: "OFF")
                demoSelector("SPEED", value: "1×")
            }

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    demoSelector("QUALITY", value: "MAXIMUM")
                    demoSelector("SPEED", value: "1×")
                }
                HStack(spacing: 10) {
                    demoSelector("AUDIO", value: "ENGLISH")
                    demoSelector("SUBTITLES", value: "OFF")
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func demoSelector(_ title: String, value: String) -> some View {
        PixelSelectorLabel(title: title, value: value, showsDisclosure: false)
            .frame(minWidth: 92)
    }
}
