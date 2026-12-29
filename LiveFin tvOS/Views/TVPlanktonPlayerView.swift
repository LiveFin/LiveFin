//
//  TVPlanktonPlayerView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/22/26.
//

import SwiftUI
import AVKit
import AVFoundation
import Combine
import JellyfinAPI

// MARK: - Jellyfin Track Models

struct PlanktonMediaStream: Decodable, Hashable {
    let Index: Int?
    let type: String? // "Audio", "Subtitle", "Video"
    let Language: String?
    let Title: String?
    let DisplayTitle: String?
    let IsDefault: Bool?
    let IsForced: Bool?

    let DeliveryUrl: String?
    let DeliveryMethod: String?
    let IsExternal: Bool?
    let Codec: String?

    enum CodingKeys: String, CodingKey {
        case Index
        case type = "Type"
        case Language
        case Title
        case DisplayTitle
        case IsDefault
        case IsForced
        case DeliveryUrl
        case DeliveryMethod
        case IsExternal
        case Codec
    }

    var safeDisplayName: String {
        if let display = DisplayTitle, !display.isEmpty { return display }
        if let title = Title, !title.isEmpty, title.lowercased() != "und" { return title }
        if let lang = Language, !lang.isEmpty {
            return Locale.current.localizedString(forLanguageCode: lang)?.capitalized ?? lang.uppercased()
        }
        return "Unknown Track"
    }
}

struct PlanktonMediaSource: Decodable {
    let Id: String?
    let Container: String?
    let MediaStreams: [PlanktonMediaStream]?
}

struct PlanktonItemMediaData: Decodable {
    let MediaSources: [PlanktonMediaSource]?
}

struct PlanktonVTTCue: Identifiable, Hashable {
    let id = UUID()
    let startTime: Double
    let endTime: Double
    let text: String
}

// MARK: - Custom Player View Representable

struct PlanktonVideoPlayer: UIViewRepresentable {
    let player: AVPlayer
    var canBecomeFocused: Bool = false
    var onSelectPress: (() -> Void)? = nil
    var onPiPStatusChanged: ((Bool) -> Void)? = nil
    var onRequestPiP: Binding<Bool>? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> PlanktonPlayerUIView {
        let view = PlanktonPlayerUIView()
        view.player = player
        context.coordinator.setupPiP(layer: view.playerLayer)
        
        let selectTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        selectTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        selectTap.cancelsTouchesInView = false
        view.addGestureRecognizer(selectTap)
        
        let touchTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        touchTap.cancelsTouchesInView = false
        view.addGestureRecognizer(touchTap)
        
        return view
    }

    func updateUIView(_ uiView: PlanktonPlayerUIView, context: Context) {
        uiView.player = player
        context.coordinator.parent = self
        context.coordinator.setupPiP(layer: uiView.playerLayer)
        
        if let req = onRequestPiP?.wrappedValue, req {
            DispatchQueue.main.async {
                self.onRequestPiP?.wrappedValue = false
                context.coordinator.startPiP()
            }
        }
    }

    final class Coordinator: NSObject, AVPictureInPictureControllerDelegate {
        var parent: PlanktonVideoPlayer
        var pipController: AVPictureInPictureController?
        private var resignActiveObserver: NSObjectProtocol?
        private var isPiPActive = false

        init(_ parent: PlanktonVideoPlayer) {
            self.parent = parent
            super.init()
            resignActiveObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self = self else { return }
                if self.parent.player.timeControlStatus == .playing && !self.isPiPActive {
                    self.startPiP()
                }
            }
        }

        deinit {
            if let obs = resignActiveObserver {
                NotificationCenter.default.removeObserver(obs)
            }
        }

        func setupPiP(layer: AVPlayerLayer) {
            guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
            if pipController == nil || pipController?.playerLayer !== layer {
                pipController = AVPictureInPictureController(playerLayer: layer)
                pipController?.delegate = self
                #if os(iOS)
                pipController?.canStartPictureInPictureAutomaticallyFromInline = true
                #endif
            }
        }

        func startPiP() {
            guard let pip = pipController, pip.isPictureInPicturePossible else { return }
            pip.startPictureInPicture()
        }

        @objc func handleTap() {
            parent.onSelectPress?()
        }

        // MARK: - AVPictureInPictureControllerDelegate
        func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
            isPiPActive = true
            parent.onPiPStatusChanged?(true)
        }

        func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
            isPiPActive = true
            parent.onPiPStatusChanged?(true)
        }

        func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
            isPiPActive = false
            parent.onPiPStatusChanged?(false)
            if UIApplication.shared.applicationState == .background {
                parent.player.pause()
            }
        }

        func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
            print("Native PiP failed: \(error.localizedDescription)")
            isPiPActive = false
            parent.onPiPStatusChanged?(false)
        }

        func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
            completionHandler(true)
        }
    }
}

class PlanktonPlayerUIView: UIView {
    var player: AVPlayer? {
        get { playerLayer.player }
        set {
            if playerLayer.player !== newValue {
                playerLayer.player = newValue
            }
            playerLayer.videoGravity = .resizeAspect
        }
    }

    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override var canBecomeFocused: Bool { false }
}

enum PlanktonFocusTarget: Hashable {
    case background
    case playPause
    case captions
    case episodes
    case pip
    case scrubber
}

enum PlanktonSettingsFocusTarget: Hashable {
    case close
    case captionsOff
    case caption(Int)
    case audio(Int)
}

// MARK: - TVPlanktonPlayerView

struct TVPlanktonPlayerView: View {
    let playlist: [JFItemDto]
    let initialIndex: Int

    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var currentIndex: Int
    @State private var activeItem: JFItemDto?

    @State private var player: AVPlayer?
    @State private var isPlaying = true
    @State private var isBuffering = true
    @State private var errorMessage: String? = nil

    @State private var controlsVisible = true
    @State private var showSettingsPanel = false
    @State private var showEpisodes = false
    @State private var onRequestPiP = false
    @State private var isNativePiPActive = false
    @State private var hideControlsTask: Task<Void, Never>?
    @FocusState private var focusedTarget: PlanktonFocusTarget?
    @FocusState private var focusedSettingsTarget: PlanktonSettingsFocusTarget?

    @State private var episodes: [JFItemDto] = []

    // Scrubber state
    @State private var currentSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    @State private var isScrubbing = false
    @State private var timeObserverToken: Any?
    @State private var endObserverToken: NSObjectProtocol?
    @State private var scrubPreviewSeconds: Double?
    @State private var scrubCommitTask: Task<Void, Never>?

    // Jellyfin-native track metadata
    @State private var mediaSourceId: String?
    @State private var mediaSourceContainer: String?
    @State private var availableAudioTracks: [PlanktonMediaStream] = []
    @State private var selectedAudioTrack: PlanktonMediaStream?
    @State private var availableSubtitleTracks: [PlanktonMediaStream] = []
    @State private var selectedSubtitleTrack: PlanktonMediaStream?

    // Native HLS subtitle group
    @State private var nativeSubtitleGroup: AVMediaSelectionGroup?
    @State private var nativeSubtitleOptions: [AVMediaSelectionOption] = []

    // Custom overlay captions
    @State private var vttCues: [PlanktonVTTCue] = []
    @State private var currentSubtitleText: String = ""

    // Playback monitors
    let playbackMonitorTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    let sessionProgressTimer = Timer.publish(every: 10.0, on: .main, in: .common).autoconnect()

    var baseServerURL: String {
        appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
    }

    init(playlist: [JFItemDto], startIndex: Int = 0) {
        self.playlist = playlist
        self.initialIndex = startIndex
        _currentIndex = State(initialValue: startIndex)
        if playlist.indices.contains(startIndex) {
            _activeItem = State(initialValue: playlist[startIndex])
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player = player {
                PlanktonVideoPlayer(
                    player: player,
                    onSelectPress: {
                        if !controlsVisible && !showSettingsPanel && !showEpisodes {
                            showControls()
                        }
                    },
                    onPiPStatusChanged: { isActive in
                        isNativePiPActive = isActive
                    },
                    onRequestPiP: $onRequestPiP
                )
                .ignoresSafeArea()

                // Invisible background interaction button active when controls are hidden
                Button(action: {
                    showControls()
                }) {
                    Rectangle()
                        .fill(Color.black.opacity(0.001))
                }
                .buttonStyle(TVClearButtonStyle())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focused($focusedTarget, equals: .background)
                .onMoveCommand { _ in
                    showControls()
                }
                .opacity(controlsVisible || showSettingsPanel || showEpisodes ? 0 : 1)
                .allowsHitTesting(!controlsVisible && !showSettingsPanel && !showEpisodes)
                .disabled(controlsVisible || showSettingsPanel || showEpisodes)

                if isBuffering && errorMessage == nil {
                    bufferImageOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    
                    ProgressView()
                        .scaleEffect(2.2)
                        .tint(.white)
                }

                if !currentSubtitleText.isEmpty {
                    VStack {
                        Spacer()
                        Text(currentSubtitleText)
                            .font(.system(size: 34, weight: .bold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(Color.black.opacity(0.8))
                            .cornerRadius(8)
                            .padding(.bottom, controlsVisible ? 260 : 80)
                    }
                    .allowsHitTesting(false)
                }

                overlayControls
                    .opacity(controlsVisible && !showSettingsPanel && !showEpisodes ? 1 : 0)
                    .allowsHitTesting(controlsVisible && !showSettingsPanel && !showEpisodes)
                    .disabled(!controlsVisible || showSettingsPanel || showEpisodes)
                    .animation(.easeInOut(duration: 0.25), value: controlsVisible)

                if showSettingsPanel {
                    settingsPanel
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }

                if showEpisodes {
                    episodesOverlay
                        .transition(.opacity)
                }
            } else if let error = errorMessage {
                errorStateView(error)
            } else {
                loadingStateView
            }
        }
        .onTapGesture {
            if !controlsVisible && !showSettingsPanel && !showEpisodes {
                showControls()
            }
        }
        .onMoveCommand { _ in
            if !controlsVisible && !showSettingsPanel && !showEpisodes {
                showControls()
            }
        }
        .defaultFocus($focusedTarget, .playPause)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onExitCommand {
            handleBackExit()
        }
        .onPlayPauseCommand {
            togglePlay()
            if !showSettingsPanel && !showEpisodes {
                showControls()
            }
        }
        .onChange(of: focusedTarget) { _, newTarget in
            if controlsVisible && newTarget != nil && newTarget != .background {
                resetHideTimer()
            }
        }
        .onAppear {
            if controlsVisible {
                focusedTarget = .playPause
                resetHideTimer()
            } else {
                focusedTarget = .background
            }
        }
        .task { await setupPlayer() }
        .onDisappear {
            if isNativePiPActive {
                return
            }
            detachTimeObserver()
            detachEndObserver()
            player?.pause()
            if let item = activeItem {
                Task { await appState.reportPlaybackStopped(itemId: item.Id, positionTicks: ticks(fromSeconds: currentSeconds)) }
            }
        }
        .onReceive(playbackMonitorTimer) { _ in
            guard let player = player else { return }
            let buffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            if isBuffering != buffering {
                withAnimation { isBuffering = buffering }
            }
        }
        .onReceive(sessionProgressTimer) { _ in
            reportProgress()
        }
    }

    private func showControls() {
        withAnimation(.easeOut(duration: 0.25)) {
            controlsVisible = true
        }
        focusedTarget = .playPause
        resetHideTimer()
    }

    private func openSettingsPanel() {
        hideControlsTask?.cancel()
        focusedTarget = nil
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            controlsVisible = false
            showSettingsPanel = true
        }
        focusInitialSettingsTarget()
    }

    private func closeSettingsPanel() {
        focusedSettingsTarget = nil
        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
            showSettingsPanel = false
            controlsVisible = true
        }
        focusedTarget = .captions
        resetHideTimer()
    }

    private func focusInitialSettingsTarget() {
        if let selectedSubtitleTrack,
           let idx = availableSubtitleTracks.firstIndex(of: selectedSubtitleTrack) {
            focusedSettingsTarget = .caption(idx)
        } else {
            focusedSettingsTarget = .captionsOff
        }
    }

    private func handleBackExit() {
        if showSettingsPanel {
            closeSettingsPanel()
            return
        }
        if showEpisodes {
            withAnimation(.spring()) { showEpisodes = false }
            showControls()
            return
        }
        dismissStream()
    }

    private var overlayControls: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center, spacing: 28) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(activeItem?.SeriesName ?? activeItem?.Name ?? "")
                            .font(.system(size: 36, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(2)
                            .shadow(radius: 4)

                        if activeItem?.Type == "Episode" {
                            Text(activeItem?.Name ?? "")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(2)
                                .shadow(radius: 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Spacer()

                    Button(action: {
                        togglePlay()
                        resetHideTimer()
                    }) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 26))
                            .frame(width: 54, height: 54)
                    }
                    .buttonStyle(.card)
                    .focused($focusedTarget, equals: .playPause)

                    Button(action: {
                        openSettingsPanel()
                    }) {
                        Image(systemName: (selectedSubtitleTrack != nil) ? "captions.bubble.fill" : "captions.bubble")
                            .font(.system(size: 24))
                            .frame(width: 54, height: 54)
                    }
                    .buttonStyle(.card)
                    .focused($focusedTarget, equals: .captions)

                    if activeItem?.Type == "Episode" && !episodes.isEmpty {
                        Button(action: {
                            showEpisodes = true
                            controlsVisible = false
                            focusedTarget = nil
                            hideControlsTask?.cancel()
                        }) {
                            Label("Episodes", systemImage: "list.bullet.rectangle")
                                .font(.system(size: 22, weight: .semibold))
                                .padding(.horizontal, 14)
                                .frame(height: 54)
                        }
                        .buttonStyle(.card)
                        .focused($focusedTarget, equals: .episodes)
                    }

                    if AVPictureInPictureController.isPictureInPictureSupported() {
                        Button(action: {
                            onRequestPiP = true
                            resetHideTimer()
                        }) {
                            Image(systemName: "pip.enter")
                                .font(.system(size: 24))
                                .frame(width: 54, height: 54)
                        }
                        .buttonStyle(.card)
                        .focused($focusedTarget, equals: .pip)
                    }
                }

                scrubberSection
            }
            .padding(.horizontal, 60)
            .padding(.top, 40)
            .padding(.bottom, 50)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var scrubberSection: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.25))
                        .frame(height: 8)

                    Capsule()
                        .fill(Color.blue)
                        .frame(width: max(geo.size.width * scrubberProgress, 0))
                        .frame(height: 8)

                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 4, height: 24)
                        .cornerRadius(2)
                        .offset(x: max((geo.size.width * scrubberProgress) - 2, 0))
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 14).fill(focusedTarget == .scrubber ? Color.white.opacity(0.2) : Color.clear))
            .focusable()
            .focused($focusedTarget, equals: .scrubber)
            .onMoveCommand { handleScrub(direction: $0) }

            HStack {
                Text(formatted(scrubPreviewSeconds ?? currentSeconds))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                Text(formatted(durationSeconds))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
            }
        }
    }

    private var scrubberProgress: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max((scrubPreviewSeconds ?? currentSeconds) / durationSeconds, 0), 1)
    }

    private func handleScrub(direction: MoveCommandDirection) {
        guard durationSeconds > 0 else { return }
        let step: Double = 15
        let base = scrubPreviewSeconds ?? currentSeconds
        let newValue: Double
        switch direction {
        case .left: newValue = max(0, base - step)
        case .right: newValue = min(durationSeconds, base + step)
        default: return
        }

        isScrubbing = true
        scrubPreviewSeconds = newValue
        resetHideTimer()

        scrubCommitTask?.cancel()
        scrubCommitTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let player = player else { return }
            let target = CMTime(seconds: newValue, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                Task { @MainActor in
                    currentSeconds = newValue
                    scrubPreviewSeconds = nil
                    isScrubbing = false
                }
            }
        }
    }

    private func formatted(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private func formattedStreamTitle(_ track: PlanktonMediaStream, fallbackPrefix: String, index: Int, total: Int) -> String {
        let name = track.safeDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name.lowercased() == "unknown track" || name.lowercased() == "unknown" || name.lowercased() == "und" {
            return total <= 1 ? fallbackPrefix : "\(fallbackPrefix) \(index + 1)"
        }
        return name
    }

    private func streamBadges(for track: PlanktonMediaStream) -> [String] {
        var badges: [String] = []
        if let codec = track.Codec?.trimmingCharacters(in: .whitespacesAndNewlines), !codec.isEmpty {
            badges.append(codec.uppercased())
        }
        if track.IsForced == true {
            badges.append("FORCED")
        } else if track.IsDefault == true {
            badges.append("DEFAULT")
        }
        if track.IsExternal == true {
            badges.append("EXT")
        }
        return badges
    }

    private var activeAudioSummary: String {
        if let selectedAudioTrack,
           let idx = availableAudioTracks.firstIndex(of: selectedAudioTrack) {
            return formattedStreamTitle(selectedAudioTrack, fallbackPrefix: "Primary Audio", index: idx, total: availableAudioTracks.count)
        }
        if let first = availableAudioTracks.first {
            return formattedStreamTitle(first, fallbackPrefix: "Primary Audio", index: 0, total: availableAudioTracks.count)
        }
        return "System Audio"
    }

    private var activeCaptionsSummary: String {
        if let selectedSubtitleTrack,
           let idx = availableSubtitleTracks.firstIndex(of: selectedSubtitleTrack) {
            return formattedStreamTitle(selectedSubtitleTrack, fallbackPrefix: "Subtitles", index: idx, total: availableSubtitleTracks.count)
        }
        return "Captions Off"
    }

    private var settingsPanel: some View {
        ZStack(alignment: .trailing) {
            LinearGradient(
                colors: [
                    Color.black.opacity(0.06),
                    Color.black.opacity(0.32),
                    Color.black.opacity(0.70)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                GlassEffectContainer(spacing: 12) {
                    HStack(alignment: .center, spacing: 14) {
                        ZStack {
                            Image(systemName: selectedSubtitleTrack != nil ? "captions.bubble.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
                        }
                        .frame(width: 44, height: 44)
                        .glassEffect(.clear, in: .circle)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Audio & Captions")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            Text("\(activeAudioSummary) • \(activeCaptionsSummary)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 12)

                        Button(action: {
                            closeSettingsPanel()
                        }) {
                            Label("Close", systemImage: "xmark")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .focused($focusedSettingsTarget, equals: .close)
                    }
                    .frame(maxWidth: .infinity)
                    .focusSection()
                }
                .padding(.horizontal, 28)
                .padding(.top, 26)
                .padding(.bottom, 20)

                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 1)
                    .padding(.horizontal, 28)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        // Captions & Subtitles Section
                        VStack(alignment: .leading, spacing: 12) {
                            TVSettingsSectionHeader(
                                title: "Captions & Subtitles",
                                icon: "captions.bubble.fill",
                                statusText: selectedSubtitleTrack == nil ? "Off" : "On"
                            )

                            let isOffSelected = (selectedSubtitleTrack == nil)
                            TVSettingsTrackOptionButton(
                                title: "Off",
                                subtitle: availableSubtitleTracks.isEmpty ? "No subtitle tracks available" : "Hide captions and subtitles",
                                icon: "captions.bubble",
                                badges: [],
                                isSelected: isOffSelected
                            ) {
                                selectSubtitleTrack(nil)
                            }
                            .focused($focusedSettingsTarget, equals: .captionsOff)

                            ForEach(Array(availableSubtitleTracks.enumerated()), id: \.offset) { index, track in
                                let isSelected = (selectedSubtitleTrack == track)
                                TVSettingsTrackOptionButton(
                                    title: formattedStreamTitle(track, fallbackPrefix: "Subtitles", index: index, total: availableSubtitleTracks.count),
                                    subtitle: track.IsExternal == true ? "External subtitle stream" : "Embedded subtitle stream",
                                    icon: "captions.bubble.fill",
                                    badges: streamBadges(for: track),
                                    isSelected: isSelected
                                ) {
                                    selectSubtitleTrack(track)
                                }
                                .focused($focusedSettingsTarget, equals: .caption(index))
                            }
                        }

                        // Audio Section
                        VStack(alignment: .leading, spacing: 12) {
                            TVSettingsSectionHeader(
                                title: "Audio",
                                icon: "speaker.wave.2.fill",
                                statusText: availableAudioTracks.count > 1 ? "\(availableAudioTracks.count) Tracks" : "Active"
                            )

                            if availableAudioTracks.isEmpty {
                                TVSettingsStaticInfoRow(
                                    title: "Default System Audio",
                                    subtitle: "Primary media audio track",
                                    icon: "waveform",
                                    badge: "ACTIVE"
                                )
                            } else if availableAudioTracks.count == 1, let singleTrack = availableAudioTracks.first {
                                TVSettingsStaticInfoRow(
                                    title: formattedStreamTitle(singleTrack, fallbackPrefix: "Primary Audio", index: 0, total: 1),
                                    subtitle: "Primary media audio track",
                                    icon: "waveform",
                                    badge: singleTrack.Codec?.uppercased() ?? "ACTIVE"
                                )
                            } else {
                                ForEach(Array(availableAudioTracks.enumerated()), id: \.offset) { index, track in
                                    let isSelected = (selectedAudioTrack == track)
                                    TVSettingsTrackOptionButton(
                                        title: formattedStreamTitle(track, fallbackPrefix: "Audio Track", index: index, total: availableAudioTracks.count),
                                        subtitle: nil,
                                        icon: isSelected ? "waveform" : "speaker.wave.2",
                                        badges: streamBadges(for: track),
                                        isSelected: isSelected
                                    ) {
                                        selectAudioTrack(track)
                                    }
                                    .focused($focusedSettingsTarget, equals: .audio(index))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 22)
                }
                .focusSection()
            }
            .frame(width: 560)
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .fill(Color.black.opacity(0.34))

                    Color.clear
                        .glassEffect(.regular, in: .rect(cornerRadius: 32))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.58), radius: 30, x: 0, y: 14)
            .padding(.vertical, 44)
            .padding(.trailing, 48)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                    if focusedSettingsTarget == nil {
                        focusInitialSettingsTarget()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .ignoresSafeArea()
        .focusSection()
    }

    @ViewBuilder private var episodesOverlay: some View {
        ZStack {
            Color.black.opacity(0.95).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 40) {
                HStack {
                    Text("Episodes")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: {
                        showEpisodes = false
                        showControls()
                    }) {
                        Image(systemName: "xmark")
                            .frame(width: 54, height: 54)
                    }
                    .buttonStyle(.card)
                }

                ScrollView {
                    LazyVStack(spacing: 24) {
                        ForEach(episodes) { ep in
                            Button(action: {
                                playNew(item: ep)
                            }) {
                                EpisodeRowView(episode: ep, baseServerURL: baseServerURL)
                                    .padding(20)
                                    .background(Color.white.opacity(0.05))
                                    .cornerRadius(16)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.bottom, 60)
                }
                .padding(.horizontal, -40)
            }
            .padding(80)
        }
    }

    private func errorStateView(_ error: String) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 64)).foregroundColor(.red)
            Text("Playback Failed").font(.system(size: 32, weight: .bold)).foregroundColor(.white)
            Text(error).font(.system(size: 22)).foregroundColor(.gray).multilineTextAlignment(.center)
        }
    }

    private var bufferImageOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            if let item = activeItem, !appState.serverURL.isEmpty {
                let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
                let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey
                let imageURL = "\(server)/Items/\(item.Id)/Images/Primary?api_key=\(token)&maxWidth=1920&quality=85"
                let thumbURL = "\(server)/Items/\(item.Id)/Images/Primary?api_key=\(token)&maxWidth=500&quality=80"
                
                ZStack {
                    CachedAsyncImage(url: URL(string: imageURL)) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                                .overlay(Color.black.opacity(0.4))
                        default:
                            CachedAsyncImage(url: URL(string: thumbURL)) { thumbPhase in
                                switch thumbPhase {
                                case .success(let thumbImage):
                                    thumbImage
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .clipped()
                                        .overlay(Color.black.opacity(0.4))
                                default:
                                    EmptyView()
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            }
        }
    }

    private var loadingStateView: some View {
        ZStack {
            bufferImageOverlay
                .allowsHitTesting(false)
            
            VStack(spacing: 24) {
                ProgressView().scaleEffect(2.2).tint(.white)
                if let item = activeItem {
                    Text("Loading \(item.Name)...")
                        .font(.title3.bold())
                        .foregroundColor(.white)
                        .shadow(radius: 6)
                }
            }
        }
    }

    private func setupPlayer() async {
        guard let item = activeItem else { return }
        await MainActor.run {
            self.isBuffering = true
            self.errorMessage = nil
        }

        await fetchMediaStreams(for: item)

        let resumeSeconds: Double?
        if let ticks = item.UserData?.PlaybackPositionTicks, ticks > 0 {
            resumeSeconds = seconds(fromTicks: ticks)
        } else {
            resumeSeconds = nil
        }

        await playCurrentSelection(resumeAt: resumeSeconds)
        await fetchEpisodes()
    }

    private func fetchMediaStreams(for item: JFItemDto) async {
        await MainActor.run {
            self.mediaSourceId = nil
            self.mediaSourceContainer = nil
            self.availableAudioTracks = []
            self.selectedAudioTrack = nil
            self.availableSubtitleTracks = []
            self.selectedSubtitleTrack = nil
            self.nativeSubtitleGroup = nil
            self.nativeSubtitleOptions = []
            self.vttCues = []
            self.currentSubtitleText = ""
        }

        guard let url = URL(string: "\(baseServerURL)/Users/\(appState.userID)/Items/\(item.Id)?Fields=MediaSources") else { return }
        var req = URLRequest(url: url)
        req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try JSONDecoder().decode(PlanktonItemMediaData.self, from: data)
            guard let source = decoded.MediaSources?.first else { return }

            await MainActor.run {
                self.mediaSourceId = source.Id
                self.mediaSourceContainer = source.Container?.lowercased()
                if let streams = source.MediaStreams {
                    self.availableAudioTracks = streams.filter { $0.type?.lowercased() == "audio" }
                    self.selectedAudioTrack = self.availableAudioTracks.first(where: { $0.IsDefault == true }) ?? self.availableAudioTracks.first

                    self.availableSubtitleTracks = streams.filter { $0.type?.lowercased() == "subtitle" }
                    self.selectedSubtitleTrack = self.availableSubtitleTracks.first(where: { $0.IsDefault == true || $0.IsForced == true })
                }
            }
        } catch {
            print("TVPlanktonPlayerView: Failed to fetch MediaSources: \(error)")
        }
    }

    private func isTextSub(_ sub: PlanktonMediaStream) -> Bool {
        let codec = sub.Codec?.lowercased() ?? ""
        return codec == "subrip" || codec == "srt" || codec == "vtt" || codec == "webvtt"
    }

    private func playCurrentSelection(resumeAt: Double?) async {
        guard let item = activeItem else { return }
        let base = baseServerURL

        await MainActor.run {
            self.isBuffering = true
        }

        let playbackInfoUrl = "\(base)/Items/\(item.Id)/PlaybackInfo?userId=\(appState.userID)&api_key=\(appState.accessToken)"
        guard let pInfoURL = URL(string: playbackInfoUrl) else { return }

        var pInfoReq = URLRequest(url: pInfoURL)
        pInfoReq.httpMethod = "POST"
        pInfoReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pInfoReq.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")

        let bodyObj: [String: Any] = [
            "UserId": appState.userID,
            "MaxStreamingBitrate": 140000000,
            "StartTimeTicks": (resumeAt != nil) ? ticks(fromSeconds: resumeAt!) : (item.UserData?.PlaybackPositionTicks ?? 0),
            "AudioStreamIndex": selectedAudioTrack?.Index ?? 1,
            "SubtitleStreamIndex": selectedSubtitleTrack?.Index ?? -1,
            "MediaSourceId": mediaSourceId ?? item.Id,
            "DeviceProfile": [
                "MaxStreamingBitrate": 140000000,
                "DirectPlayProfiles": [
                    ["Container": "mp4,m4v,mov", "Type": "Video", "VideoCodec": "h264,hevc,vp9,av1", "AudioCodec": "aac,mp3,ac3,eac3,opus,flac"],
                    ["Container": "mkv", "Type": "Video", "VideoCodec": "h264,hevc,vp9,av1", "AudioCodec": "aac,mp3,ac3,eac3,opus,flac"]
                ]
            ]
        ]
        pInfoReq.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        do {
            let (data, _) = try await URLSession.shared.data(for: pInfoReq)
            let decoded = try JSONDecoder().decode(PlanktonItemMediaData.self, from: data)

            var playUrlStr: String?

            if let source = decoded.MediaSources?.first {
                if let directStreamUrl = source.MediaStreams?.first(where: { $0.type?.lowercased() == "video" })?.DeliveryUrl, !directStreamUrl.isEmpty {
                    let prefix = directStreamUrl.hasPrefix("/") ? "" : "/"
                    playUrlStr = "\(base)\(prefix)\(directStreamUrl)"
                } else {
                    let directPath = "\(base)/Videos/\(item.Id)/stream.\(source.Container ?? "mp4")?static=true&api_key=\(appState.accessToken)"
                    playUrlStr = directPath
                }
            }

            guard let finalStr = playUrlStr, let playURL = URL(string: finalStr) else {
                await MainActor.run {
                    self.isBuffering = false
                    self.errorMessage = "Could not form playback stream URL."
                }
                return
            }

            await MainActor.run {
                detachTimeObserver()
                detachEndObserver()

                let asset = AVURLAsset(url: playURL)
                let playerItem = AVPlayerItem(asset: asset)

                if let currentP = self.player {
                    currentP.replaceCurrentItem(with: playerItem)
                } else {
                    self.player = AVPlayer(playerItem: playerItem)
                }

                if let targetSec = resumeAt, targetSec > 0 {
                    let seekTime = CMTime(seconds: targetSec, preferredTimescale: 600)
                    self.player?.seek(to: seekTime, toleranceBefore: .zero, toleranceAfter: .zero)
                }

                self.player?.play()
                self.isPlaying = true
                self.isBuffering = false

                self.attachTimeObserver()
                self.attachEndObserver()
                self.loadNativeSubtitleGroup(asset: asset)
                self.resetHideTimer()
            }
        } catch {
            await MainActor.run {
                self.isBuffering = false
                self.errorMessage = "Failed to initiate playback: \(error.localizedDescription)"
            }
        }
    }

    private func attachTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak player] time in
            guard !self.isScrubbing else { return }
            let sec = time.seconds.isFinite ? time.seconds : 0
            self.currentSeconds = sec

            if let item = player?.currentItem, item.duration.isNumeric {
                self.durationSeconds = item.duration.seconds
            }

            self.updateSubtitleOverlay(at: sec)
        }
    }

    private func detachTimeObserver() {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        scrubCommitTask?.cancel()
    }

    private func attachEndObserver() {
        endObserverToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player?.currentItem,
            queue: .main
        ) { _ in
            self.playNextInPlaylist()
        }
    }

    private func detachEndObserver() {
        if let token = endObserverToken {
            NotificationCenter.default.removeObserver(token)
            endObserverToken = nil
        }
    }

    private func reportProgress() {
        guard let item = activeItem, currentSeconds > 0 else { return }
        let base = baseServerURL
        let positionTicks = ticks(fromSeconds: currentSeconds)

        guard let url = URL(string: "\(base)/Sessions/Playing/Progress?api_key=\(appState.accessToken)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")

        let body: [String: Any] = [
            "ItemId": item.Id,
            "PositionTicks": positionTicks,
            "IsPaused": !isPlaying,
            "EventName": "timeupdate"
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req).resume()
    }

    private func selectAudioTrack(_ track: PlanktonMediaStream) {
        guard selectedAudioTrack != track else { return }
        selectedAudioTrack = track
        Task { await playCurrentSelection(resumeAt: currentSeconds) }
    }

    private func selectSubtitleTrack(_ option: PlanktonMediaStream?) {
        guard selectedSubtitleTrack != option else { return }
        selectedSubtitleTrack = option

        vttCues = []
        currentSubtitleText = ""

        if let group = nativeSubtitleGroup {
            player?.currentItem?.select(nil, in: group)
        }

        guard let selectedSub = option else { return }

        if let group = nativeSubtitleGroup,
           let nativeOption = nativeSubtitleOptions.first(where: {
               $0.displayName == selectedSub.safeDisplayName || $0.extendedLanguageTag == selectedSub.Language
           }) {
            player?.currentItem?.select(nativeOption, in: group)
            return
        }

        if isTextSub(selectedSub) {
            fetchExternalSubtitlePayload(selectedSub)
        } else {
            Task { await playCurrentSelection(resumeAt: currentSeconds) }
        }
    }

    private func loadNativeSubtitleGroup(asset: AVAsset) {
        Task {
            if let group = try? await asset.loadMediaSelectionGroup(for: .legible) {
                await MainActor.run {
                    self.nativeSubtitleGroup = group
                    self.nativeSubtitleOptions = group.options
                }
            }
        }
    }

    private func fetchExternalSubtitlePayload(_ option: PlanktonMediaStream) {
        guard let item = activeItem else { return }
        let base = baseServerURL

        let subtitleUrlString: String
        if let deliveryUrl = option.DeliveryUrl, !deliveryUrl.isEmpty {
            let prefix = deliveryUrl.hasPrefix("/") ? "" : "/"
            subtitleUrlString = "\(base)\(prefix)\(deliveryUrl)\(deliveryUrl.contains("?") ? "&" : "?")api_key=\(appState.accessToken)"
        } else {
            guard let sourceId = mediaSourceId else { return }
            subtitleUrlString = "\(base)/Videos/\(item.Id)/\(sourceId)/Subtitles/\(option.Index ?? 0)/0/Stream.vtt?api_key=\(appState.accessToken)"
        }

        guard let url = URL(string: subtitleUrlString) else { return }

        Task {
            do {
                var req = URLRequest(url: url)
                req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let vttText = String(data: data, encoding: .utf8) else { return }
                let cues = parseVTT(vttText)
                await MainActor.run { self.vttCues = cues }
            } catch {
                print("TVPlanktonPlayerView: Failed to fetch WebVTT stream: \(error)")
            }
        }
    }

    private func updateSubtitleOverlay(at time: Double) {
        guard !vttCues.isEmpty else { return }
        if let cue = vttCues.first(where: { time >= $0.startTime && time <= $0.endTime }) {
            if currentSubtitleText != cue.text { currentSubtitleText = cue.text }
        } else if !currentSubtitleText.isEmpty {
            currentSubtitleText = ""
        }
    }

    private func parseVTTTime(_ timeString: String) -> Double? {
        let cleanString = timeString.trimmingCharacters(in: .whitespacesAndNewlines)
        let timeParts = cleanString.components(separatedBy: CharacterSet(charactersIn: ".,"))
        let mainTime = timeParts[0]
        let fraction = timeParts.count > 1 ? (Double("0." + timeParts[1]) ?? 0.0) : 0.0

        let parts = mainTime.components(separatedBy: ":")
        var secondsValue: Double = 0
        if parts.count == 3 {
            secondsValue += (Double(parts[0]) ?? 0) * 3600
            secondsValue += (Double(parts[1]) ?? 0) * 60
            secondsValue += (Double(parts[2]) ?? 0)
        } else if parts.count == 2 {
            secondsValue += (Double(parts[0]) ?? 0) * 60
            secondsValue += (Double(parts[1]) ?? 0)
        } else {
            return nil
        }
        return secondsValue + fraction
    }

    private func parseVTT(_ vttText: String) -> [PlanktonVTTCue] {
        var cues: [PlanktonVTTCue] = []
        let text = vttText.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = text.components(separatedBy: "\n")

        var i = 0
        while i < lines.count {
            let line = lines[i]
            if line.contains("-->") {
                let parts = line.components(separatedBy: "-->")
                if parts.count == 2 {
                    let startStr = parts[0].trimmingCharacters(in: .whitespaces)
                    let endStr = parts[1].trimmingCharacters(in: .whitespaces).components(separatedBy: .whitespaces).first ?? parts[1].trimmingCharacters(in: .whitespaces)

                    if let start = parseVTTTime(startStr), let end = parseVTTTime(endStr) {
                        var textLines: [String] = []
                        i += 1
                        while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty && !lines[i].contains("-->") {
                            textLines.append(lines[i].trimmingCharacters(in: .whitespaces))
                            i += 1
                        }
                        let cleanText = textLines.joined(separator: "\n").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                        if !cleanText.isEmpty {
                            cues.append(PlanktonVTTCue(startTime: start, endTime: end, text: cleanText))
                        }
                        continue
                    }
                }
            }
            i += 1
        }
        return cues
    }

    private func fetchEpisodes() async {
        guard let item = activeItem, item.Type == "Episode", let seriesId = item.SeriesId else { return }

        guard let url = URL(string: "\(baseServerURL)/Shows/\(seriesId)/Episodes?userId=\(appState.userID)&Fields=Overview,ImageTags,UserData,RunTimeTicks") else { return }
        var req = URLRequest(url: url)
        req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            struct Resp: Decodable { let Items: [JFItemDto] }
            let decoded = try JSONDecoder().decode(Resp.self, from: data)
            await MainActor.run { self.episodes = decoded.Items }
        } catch {
            print("TVPlanktonPlayerView: Failed to fetch episodes menu data")
        }
    }

    private func playNew(item: JFItemDto) {
        if let idx = playlist.firstIndex(where: { $0.Id == item.Id }) {
            currentIndex = idx
        }
        let previousItem = activeItem
        activeItem = item
        showEpisodes = false
        Task {
            if let previous = previousItem {
                await appState.reportPlaybackStopped(itemId: previous.Id, positionTicks: ticks(fromSeconds: currentSeconds))
            }
            await setupPlayer()
        }
    }

    private func playNextInPlaylist() {
        let previousItem = activeItem
        if currentIndex + 1 < playlist.count {
            currentIndex += 1
            activeItem = playlist[currentIndex]
            Task {
                if let previous = previousItem {
                    await appState.reportPlaybackStopped(itemId: previous.Id, positionTicks: 0)
                }
                await setupPlayer()
            }
        } else {
            Task {
                if let previous = previousItem {
                    await appState.reportPlaybackStopped(itemId: previous.Id, positionTicks: 0)
                }
                await MainActor.run { dismissStream() }
            }
        }
    }

    // MARK: - Transport

    private func togglePlay() {
        isPlaying.toggle()
        isPlaying ? player?.play() : player?.pause()
    }
    
    private func dismissStream() {
        player?.pause()
        if let item = activeItem {
            Task { await appState.reportPlaybackStopped(itemId: item.Id, positionTicks: ticks(fromSeconds: currentSeconds)) }
        }
        dismiss()
    }

    private func resetHideTimer() {
        hideControlsTask?.cancel()
        guard !showSettingsPanel && !showEpisodes else { return }
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        controlsVisible = false
                    }
                    focusedTarget = .background
                }
            }
        }
    }

    // MARK: - Tick helpers

    private func ticks(fromSeconds seconds: Double) -> Int64 {
        Int64(max(0, seconds) * 10_000_000)
    }

    private func seconds(fromTicks ticks: Int64) -> Double {
        Double(ticks) / 10_000_000.0
    }
}
