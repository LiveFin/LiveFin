//
//  TVDragonetPlayerView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/22/26.
//

import SwiftUI
import Combine
import AVKit
import AVFoundation

struct DragonetPlayerPlayer: UIViewRepresentable {
    let player: AVPlayer
    var canBecomeFocused: Bool = false
    var onSelectPress: (() -> Void)? = nil
    var onSwipeDown: (() -> Void)? = nil
    var onSwipeUp: (() -> Void)? = nil
    var onPiPStatusChanged: ((Bool) -> Void)? = nil
    var onRequestPiP: Binding<Bool>? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> DragonetPlayerUIView {
        let view = DragonetPlayerUIView()
        view.player = player
        context.coordinator.setupPiP(layer: view.playerLayer)
        
        let selectTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        selectTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        selectTap.cancelsTouchesInView = false
        view.addGestureRecognizer(selectTap)
        
        let touchTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap))
        touchTap.cancelsTouchesInView = false
        view.addGestureRecognizer(touchTap)
        
        let swipeDown = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSwipeDown))
        swipeDown.direction = .down
        swipeDown.cancelsTouchesInView = false
        view.addGestureRecognizer(swipeDown)

        let swipeUp = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSwipeUp))
        swipeUp.direction = .up
        swipeUp.cancelsTouchesInView = false
        view.addGestureRecognizer(swipeUp)
        
        return view
    }

    func updateUIView(_ uiView: DragonetPlayerUIView, context: Context) {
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
        var parent: DragonetPlayerPlayer
        var pipController: AVPictureInPictureController?
        private var resignActiveObserver: NSObjectProtocol?
        private var isPiPActive = false

        init(_ parent: DragonetPlayerPlayer) {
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

        @objc func handleSwipeDown() {
            parent.onSwipeDown?()
        }

        @objc func handleSwipeUp() {
            parent.onSwipeUp?()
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

class DragonetPlayerUIView: UIView {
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

enum DragonetFocusTarget: Hashable {
    case background
    case playPause
    case captions
    case channels
    case multiView
    case pip
    case scrubber
}

enum DragonetQuickSwitchAction: Hashable {
    case close
}

enum DragonetSettingsFocusTarget: Hashable {
    case close
    case captionsOff
    case caption(Int)
    case audio(Int)
}

struct TVMultiViewSession: Identifiable {
    let id = UUID()
    let channel: JFChannel
    let program: JFProgram?
    let existingPlayer: AVPlayer?
}

struct TVDragonetPlayerView: View {
    let initialChannel: JFChannel
    var customPlayer: AVPlayer? = nil
    var initialChannels: [JFChannel] = []
    var initialPrograms: [String: JFProgram] = [:]
    var onMinimize: (() -> Void)? = nil
    var onChannelChanged: ((JFChannel) -> Void)? = nil
    var onPlayerChanged: ((AVPlayer?) -> Void)? = nil
    
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    
    @State private var currentChannel: JFChannel
    @State private var channels: [JFChannel] = []
    @State private var channelPrograms: [String: JFProgram] = [:]
    @State private var player: AVPlayer?
    @State private var managesOwnPlayer = false
    @State private var suppressChannelReloadForId: String? = nil
    @State private var errorMessage: String? = nil
    @State private var isBuffering = true
    @State private var hasRenderedVideo = false
    @State private var lastPlaybackTime: CMTime = .invalid
    
    @State private var controlsVisible = true
    @State private var isPlaying = true
    @State private var multiViewSession: TVMultiViewSession?
    @State private var showChannelDrawer = false
    @State private var showSettingsPanel = false
    @State private var onRequestPiP = false
    @State private var isNativePiPActive = false
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var channelDrawerDismissTask: Task<Void, Never>?
    @FocusState private var focusedTarget: DragonetFocusTarget?
    @FocusState private var focusedChannelId: String?
    @FocusState private var focusedDrawerAction: DragonetQuickSwitchAction?
    @FocusState private var focusedSettingsTarget: DragonetSettingsFocusTarget?
    
    // Scrubber state & program timing
    @State private var streamStartAbsoluteDate: Date = Date()
    @State private var currentSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    @State private var isScrubbing = false
    @State private var isAtLiveEdge = true
    @State private var timeObserverToken: Any?
    @State private var scrubPreviewSeconds: Double?
    @State private var scrubCommitTask: Task<Void, Never>?
    
    // Track selection state
    @State private var legibleGroup: AVMediaSelectionGroup?
    @State private var audibleGroup: AVMediaSelectionGroup?
    @State private var legibleOptions: [AVMediaSelectionOption] = []
    @State private var audibleOptions: [AVMediaSelectionOption] = []
    @State private var selectedLegibleOption: AVMediaSelectionOption? = nil
    @State private var selectedAudibleOption: AVMediaSelectionOption? = nil
    
    // Playback monitor
    let playbackMonitorTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    
    init(
        channel: JFChannel,
        customPlayer: AVPlayer? = nil,
        initialChannels: [JFChannel] = [],
        initialPrograms: [String: JFProgram] = [:],
        onMinimize: (() -> Void)? = nil,
        onChannelChanged: ((JFChannel) -> Void)? = nil,
        onPlayerChanged: ((AVPlayer?) -> Void)? = nil
    ) {
        self.initialChannel = channel
        self.customPlayer = customPlayer
        self.initialChannels = initialChannels
        self.initialPrograms = initialPrograms
        self.onMinimize = onMinimize
        self.onChannelChanged = onChannelChanged
        self.onPlayerChanged = onPlayerChanged
        self._currentChannel = State(initialValue: channel)
        self._channels = State(initialValue: initialChannels)
        self._channelPrograms = State(initialValue: initialPrograms)
        if let customPlayer = customPlayer {
            self._player = State(initialValue: customPlayer)
            self._isBuffering = State(initialValue: true)
            self._hasRenderedVideo = State(initialValue: false)
        }
    }
    
    // MARK: - Program Time Properties
    private var programStartDate: Date {
        appState.currentProgramStartDate ?? streamStartAbsoluteDate.addingTimeInterval(-1800)
    }
    
    private var programEndDate: Date {
        appState.currentProgramEndDate ?? programStartDate.addingTimeInterval(3600)
    }
    
    private var totalProgramDuration: Double {
        max(programEndDate.timeIntervalSince(programStartDate), 1)
    }
    
    private var currentAbsoluteDate: Date {
        if isAtLiveEdge {
            return Date()
        }
        return streamStartAbsoluteDate.addingTimeInterval(scrubPreviewSeconds ?? currentSeconds)
    }
    
    private var programProgress: Double {
        let elapsed = currentAbsoluteDate.timeIntervalSince(programStartDate)
        return min(max(elapsed / totalProgramDuration, 0), 1)
    }
    
    private var userStreamStartProgress: Double {
        let elapsed = streamStartAbsoluteDate.timeIntervalSince(programStartDate)
        return min(max(elapsed / totalProgramDuration, 0), 1)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            if let player = player {
                if multiViewSession == nil {
                    DragonetPlayerPlayer(
                        player: player,
                        onSelectPress: {
                            if !controlsVisible && !showChannelDrawer && !showSettingsPanel {
                                showControls()
                            }
                        },
                        onSwipeDown: {
                            if !showChannelDrawer && !showSettingsPanel {
                                openChannelDrawer()
                            }
                        },
                        onPiPStatusChanged: { isActive in
                            isNativePiPActive = isActive
                        },
                        onRequestPiP: $onRequestPiP
                    )
                    .ignoresSafeArea()
                }
                
                // Invisible background interaction button active when controls and drawer are hidden
                Button(action: {
                    showControls()
                }) {
                    Rectangle()
                        .fill(Color.black.opacity(0.001))
                }
                .buttonStyle(TVClearButtonStyle())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focused($focusedTarget, equals: .background)
                .onMoveCommand { direction in
                    if direction == .down {
                        openChannelDrawer()
                    } else {
                        showControls()
                    }
                }
                .opacity(controlsVisible || showSettingsPanel || showChannelDrawer ? 0 : 1)
                .allowsHitTesting(!controlsVisible && !showSettingsPanel && !showChannelDrawer)
                .disabled(controlsVisible || showSettingsPanel || showChannelDrawer)
                
                // Buffer Image Overlay (Program artwork / channel fallback)
                bufferImageOverlay
                    .zIndex(1)
                    .allowsHitTesting(false)
                    .opacity((!hasRenderedVideo || isBuffering) && errorMessage == nil ? 1 : 0)
                    .animation(.easeInOut(duration: 0.35), value: hasRenderedVideo)
                    .animation(.easeInOut(duration: 0.2), value: isBuffering)
                
                // Spinner & Channel Title while buffering or preparing playback
                if (!hasRenderedVideo || isBuffering) && errorMessage == nil {
                    VStack(spacing: 20) {
                        ProgressView()
                            .scaleEffect(2.2)
                            .tint(.white)
                        
                    }
                    .zIndex(2)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
                
                overlayControls
                    .zIndex(3)
                    .opacity(controlsVisible && !showChannelDrawer && !showSettingsPanel ? 1 : 0)
                    .allowsHitTesting(controlsVisible && !showChannelDrawer && !showSettingsPanel)
                    .disabled(!controlsVisible || showChannelDrawer || showSettingsPanel)
                    .animation(.easeInOut(duration: 0.25), value: controlsVisible)
                
                if showChannelDrawer {
                    channelSwitchDrawer
                        .zIndex(4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                
                if showSettingsPanel {
                    settingsPanel
                        .zIndex(5)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            } else if let error = errorMessage {
                errorStateView(error)
            } else {
                loadingStateView
            }
        }
        .onTapGesture {
            if !controlsVisible && !showChannelDrawer && !showSettingsPanel {
                showControls()
            }
        }
        .onMoveCommand { direction in
            guard !showChannelDrawer && !showSettingsPanel else { return }
            if direction == .down {
                openChannelDrawer()
            } else if !controlsVisible {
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
            isPlaying.toggle()
            isPlaying ? player?.play() : player?.pause()
            if !showChannelDrawer && !showSettingsPanel {
                showControls()
            }
        }
        .onChange(of: focusedTarget) { _, newTarget in
            if controlsVisible && newTarget != nil && newTarget != .background && !showChannelDrawer && !showSettingsPanel {
                resetHideTimer()
            }
        }
        .onChange(of: showChannelDrawer) { _, isShown in
            if isShown {
                resetChannelDrawerTimer()
            } else {
                channelDrawerDismissTask?.cancel()
                channelDrawerDismissTask = nil
            }
        }
        .onChange(of: focusedChannelId) { _, newChannelId in
            if showChannelDrawer && newChannelId != nil {
                resetChannelDrawerTimer()
            }
        }
        .onChange(of: focusedDrawerAction) { _, newAction in
            if showChannelDrawer && newAction != nil {
                resetChannelDrawerTimer()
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
        .task {
            await fetchChannelsAndPrograms()
            await setupPlayer()
            
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                await fetchAiringPrograms()
            }
        }
        .onChange(of: customPlayer) { _, newPlayer in
            if let newPlayer = newPlayer, self.player !== newPlayer {
                self.player = newPlayer
                self.hasRenderedVideo = false
                self.isBuffering = true
                self.streamStartAbsoluteDate = Date()
                self.isAtLiveEdge = true
                self.lastPlaybackTime = .invalid
                self.attachTimeObserver()
                self.loadMediaSelectionOptions()
            }
        }
        .onChange(of: currentChannel.id) { oldId, newId in
            guard oldId != newId else { return }
            if suppressChannelReloadForId == newId {
                suppressChannelReloadForId = nil
                return
            }
            managesOwnPlayer = true
            detachTimeObserver()
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            self.player = nil
            self.errorMessage = nil
            self.isBuffering = true
            self.hasRenderedVideo = false
            self.isAtLiveEdge = true
            self.lastPlaybackTime = .invalid
            self.showSettingsPanel = false
            appState.stopEPGPolling()
            Task {
                appState.reportPlaybackStopped(itemId: oldId, positionTicks: 0)
                await fetchAiringPrograms()
                await setupPlayer()
            }
        }
        .onChange(of: appState.currentProgramId) { _, _ in
            Task {
                await fetchAiringPrograms()
            }
        }
        .onDisappear {
            channelDrawerDismissTask?.cancel()
            channelDrawerDismissTask = nil
            hideControlsTask?.cancel()
            hideControlsTask = nil
            if isNativePiPActive {
                return
            }
            detachTimeObserver()
            if onMinimize == nil {
                player?.pause()
                appState.stopEPGPolling()
                Task { appState.reportPlaybackStopped(itemId: currentChannel.id, positionTicks: 0) }
            }
        }
        .onReceive(playbackMonitorTimer) { _ in
            guard multiViewSession == nil, let player = player else { return }
            
            let buffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            if isBuffering != buffering {
                withAnimation { isBuffering = buffering }
            }
            
            if player.status == .failed || player.currentItem?.status == .failed {
                Task {
                    player.pause()
                    self.isBuffering = true
                    self.hasRenderedVideo = false
                    await setupPlayer()
                }
            }
        }
        .fullScreenCover(item: $multiViewSession) { session in
            TVMultiViewPlayerView(
                channel: session.channel,
                program: session.program ?? channelPrograms[session.channel.id],
                existingPlayer: session.existingPlayer,
                availableChannels: channels,
                channelPrograms: channelPrograms,
                onSelectStreamToKeep: { selectedChannel, keptPlayer in
                    adoptStreamFromMultiView(channel: selectedChannel, keptPlayer: keptPlayer)
                }
            )
            .environmentObject(appState)
        }
    }
    
    private func showControls() {
        withAnimation(.easeOut(duration: 0.25)) {
            controlsVisible = true
        }
        focusedTarget = .playPause
        resetHideTimer()
    }
    
    private func openChannelDrawer() {
        guard !showSettingsPanel else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            showChannelDrawer = true
        }
        controlsVisible = false
        hideControlsTask?.cancel()
        focusedTarget = nil
        if channels.contains(where: { $0.id == currentChannel.id }) {
            focusedChannelId = currentChannel.id
        } else if let firstId = channels.first?.id {
            focusedChannelId = firstId
        } else {
            focusedDrawerAction = .close
        }
        resetChannelDrawerTimer()
    }

    private func closeChannelDrawer(restoreControls: Bool) {
        channelDrawerDismissTask?.cancel()
        channelDrawerDismissTask = nil
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            showChannelDrawer = false
        }
        focusedChannelId = nil
        focusedDrawerAction = nil
        if restoreControls {
            showControls()
        } else if controlsVisible {
            focusedTarget = .playPause
            resetHideTimer()
        } else {
            focusedTarget = .background
        }
    }

    private func resetChannelDrawerTimer() {
        channelDrawerDismissTask?.cancel()
        guard showChannelDrawer else { return }
        channelDrawerDismissTask = Task {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    guard showChannelDrawer else { return }
                    closeChannelDrawer(restoreControls: false)
                }
            }
        }
    }

    private func openSettingsPanel() {
        channelDrawerDismissTask?.cancel()
        channelDrawerDismissTask = nil
        hideControlsTask?.cancel()
        focusedTarget = nil
        focusedChannelId = nil
        focusedDrawerAction = nil
        if legibleGroup == nil && audibleGroup == nil {
            loadMediaSelectionOptions()
        } else {
            updateCurrentSelections()
        }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            showChannelDrawer = false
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
        if let selectedLegibleOption,
           let idx = legibleOptions.firstIndex(of: selectedLegibleOption) {
            focusedSettingsTarget = .caption(idx)
        } else {
            focusedSettingsTarget = .captionsOff
        }
    }

    private func handleBackExit() {
        if showChannelDrawer {
            closeChannelDrawer(restoreControls: true)
            return
        }
        if showSettingsPanel {
            closeSettingsPanel()
            return
        }
        if multiViewSession != nil {
            multiViewSession = nil
            showControls()
            return
        }
        detachTimeObserver()
        if onMinimize == nil {
            player?.pause()
        }
        if let onMinimize = onMinimize {
            onMinimize()
        } else {
            dismiss()
        }
    }
    
    private func switchChannel(to channel: JFChannel) {
        guard channel.id != currentChannel.id else {
            closeChannelDrawer(restoreControls: false)
            return
        }
        closeChannelDrawer(restoreControls: false)
        managesOwnPlayer = true
        self.currentChannel = channel
        self.onChannelChanged?(channel)
    }

    private func adoptStreamFromMultiView(channel selectedChannel: JFChannel, keptPlayer: AVPlayer?) {
        let oldId = currentChannel.id
        if selectedChannel.id == oldId {
            if let keptPlayer = keptPlayer {
                if self.player !== keptPlayer {
                    detachTimeObserver()
                    self.player?.pause()
                    self.player?.replaceCurrentItem(with: nil)
                    self.player = keptPlayer
                    self.onPlayerChanged?(keptPlayer)
                    self.attachTimeObserver()
                    self.loadMediaSelectionOptions()
                }
                self.errorMessage = nil
                self.isBuffering = false
                self.hasRenderedVideo = true
                keptPlayer.isMuted = false
                if isPlaying {
                    keptPlayer.play()
                }
            } else if isPlaying {
                self.player?.isMuted = false
                self.player?.play()
            }
            return
        }

        managesOwnPlayer = true
        if let keptPlayer = keptPlayer {
            detachTimeObserver()
            if self.player !== keptPlayer {
                self.player?.pause()
                self.player?.replaceCurrentItem(with: nil)
            }
            appState.stopEPGPolling()
            Task {
                appState.reportPlaybackStopped(itemId: oldId, positionTicks: 0)
            }

            suppressChannelReloadForId = selectedChannel.id
            self.currentChannel = selectedChannel
            self.player = keptPlayer
            self.errorMessage = nil
            self.isBuffering = false
            self.hasRenderedVideo = true
            self.isAtLiveEdge = true
            self.streamStartAbsoluteDate = Date()
            self.lastPlaybackTime = .invalid
            self.showSettingsPanel = false

            keptPlayer.isMuted = false
            if isPlaying {
                keptPlayer.play()
            }

            self.attachTimeObserver()
            self.loadMediaSelectionOptions()
            appState.reportPlaybackStart(itemId: selectedChannel.id)
            appState.startEPGPolling(for: selectedChannel.id)

            self.onChannelChanged?(selectedChannel)
            self.onPlayerChanged?(keptPlayer)
        } else {
            self.currentChannel = selectedChannel
            self.onChannelChanged?(selectedChannel)
        }
    }
    
    private func setupPlayer() async {
        appState.reportPlaybackStart(itemId: currentChannel.id)
        appState.startEPGPolling(for: currentChannel.id)
        
        guard player == nil else {
            attachTimeObserver()
            loadMediaSelectionOptions()
            return
        }
        
        // If parent coordinator manages initial player creation, wait for customPlayer
        if onMinimize != nil && customPlayer == nil && !managesOwnPlayer {
            return
        }
        
        await MainActor.run {
            self.hasRenderedVideo = false
            self.isBuffering = true
            self.isAtLiveEdge = true
            self.streamStartAbsoluteDate = Date()
        }
        
        let targetChannelId = currentChannel.id
        let resolved = await JFOpenLiveStreamService.resolveStreamURLWithSession(
            appState: appState,
            channelId: targetChannelId,
            debug: true
        )
        
        guard let urlString = resolved.url, let url = URL(string: urlString) else {
            await MainActor.run {
                guard self.currentChannel.id == targetChannelId else { return }
                self.errorMessage = "Failed to load channel stream."
                self.isBuffering = false
            }
            return
        }
        
        await MainActor.run {
            guard self.currentChannel.id == targetChannelId else { return }
            let newPlayer = AVPlayer(url: url)
            self.player = newPlayer
            self.onPlayerChanged?(newPlayer)
            self.streamStartAbsoluteDate = Date()
            self.isAtLiveEdge = true
            self.hasRenderedVideo = false
            self.isBuffering = true
            newPlayer.play()
            self.isPlaying = true
            self.attachTimeObserver()
            self.loadMediaSelectionOptions()
            self.resetHideTimer()
        }
    }
    
    private func attachTimeObserver() {
        detachTimeObserver()
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak player] time in
            guard let player = player else { return }
            let sec = time.seconds.isFinite ? time.seconds : 0
            
            // Track when the first frame of video begins rendering
            if sec > 0 && time != self.lastPlaybackTime {
                if !self.hasRenderedVideo {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        self.hasRenderedVideo = true
                    }
                }
                if self.isBuffering {
                    withAnimation {
                        self.isBuffering = false
                    }
                }
            }
            self.lastPlaybackTime = time
            
            guard !self.isScrubbing else { return }
            self.currentSeconds = sec
            
            if let item = player.currentItem, item.duration.isNumeric {
                self.durationSeconds = item.duration.seconds
            }
            
            self.checkLiveEdge()
        }
    }
    
    private func checkLiveEdge() {
        guard let item = player?.currentItem else { return }
        if let last = item.seekableTimeRanges.last?.timeRangeValue {
            let seekableEnd = last.end.seconds
            let current = item.currentTime().seconds
            if current.isFinite && seekableEnd.isFinite {
                let lag = seekableEnd - current
                if !isScrubbing {
                    if lag <= 10 {
                        if !isAtLiveEdge {
                            withAnimation { isAtLiveEdge = true }
                        }
                    } else if lag > 15 {
                        if isAtLiveEdge {
                            withAnimation { isAtLiveEdge = false }
                        }
                    }
                }
            }
        }
    }
    
    private func detachTimeObserver() {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        scrubCommitTask?.cancel()
    }
    
    private func loadMediaSelectionOptions() {
        guard let asset = player?.currentItem?.asset else { return }
        
        Task {
            if let legible = try? await asset.loadMediaSelectionGroup(for: .legible) {
                await MainActor.run {
                    self.legibleGroup = legible
                    self.legibleOptions = legible.options
                }
            }
            if let audible = try? await asset.loadMediaSelectionGroup(for: .audible) {
                await MainActor.run {
                    self.audibleGroup = audible
                    self.audibleOptions = audible.options
                }
            }
            await MainActor.run {
                self.updateCurrentSelections()
            }
        }
    }
    
    private func updateCurrentSelections() {
        guard let currentItem = player?.currentItem else { return }
        let selection = currentItem.currentMediaSelection
        if let g = legibleGroup {
            selectedLegibleOption = selection.selectedMediaOption(in: g)
        }
        if let g = audibleGroup {
            selectedAudibleOption = selection.selectedMediaOption(in: g)
        }
    }
    
    private func resetHideTimer() {
        hideControlsTask?.cancel()
        guard !showSettingsPanel && !showChannelDrawer else { return }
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
    
    // MARK: - Audio & Captions Track Formatting Helpers

    private func isPlaceholderTrackLabel(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty
            || trimmed == "unknown"
            || trimmed == "unknown language"
            || trimmed == "und"
            || trimmed == "undetermined"
            || trimmed == "default"
    }

    private func localizedLanguageLabel(for option: AVMediaSelectionOption) -> String? {
        if let tag = option.extendedLanguageTag?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tag.isEmpty,
           tag.lowercased() != "und" {
            if let localized = Locale.current.localizedString(forIdentifier: tag),
               !isPlaceholderTrackLabel(localized) {
                return localized.localizedCapitalized
            }
            if let localized = Locale.current.localizedString(forLanguageCode: tag),
               !isPlaceholderTrackLabel(localized) {
                return localized.localizedCapitalized
            }
        }
        if let locale = option.locale {
            let id = locale.identifier
            if id.lowercased() != "und",
               let localized = Locale.current.localizedString(forIdentifier: id),
               !isPlaceholderTrackLabel(localized) {
                return localized.localizedCapitalized
            }
        }
        return nil
    }

    private func formattedAudioTrackTitle(for option: AVMediaSelectionOption, index: Int, total: Int) -> String {
        let localizedDisplay = option.displayName(with: .current).trimmingCharacters(in: .whitespacesAndNewlines)
        if !isPlaceholderTrackLabel(localizedDisplay) {
            return localizedDisplay
        }
        let rawDisplay = option.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !isPlaceholderTrackLabel(rawDisplay) {
            return rawDisplay
        }
        if let lang = localizedLanguageLabel(for: option) {
            return lang
        }
        if option.hasMediaCharacteristic(.describesVideoForAccessibility) {
            return "Audio Description"
        }
        if total <= 1 || option.hasMediaCharacteristic(.isMainProgramContent) {
            return "Primary Audio"
        }
        return "Audio Track \(index + 1)"
    }

    private func audioTrackBadges(for option: AVMediaSelectionOption) -> [String] {
        var badges: [String] = []
        if option.hasMediaCharacteristic(.describesVideoForAccessibility) {
            badges.append("AD")
        }
        if let tag = option.extendedLanguageTag?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tag.isEmpty,
           tag.lowercased() != "und" {
            let code = String(tag.prefix(3)).uppercased()
            if !badges.contains(code) {
                badges.append(code)
            }
        }
        if option.hasMediaCharacteristic(.isMainProgramContent) && audibleOptions.count > 1 {
            badges.append("MAIN")
        }
        return badges
    }

    private func formattedCaptionTrackTitle(for option: AVMediaSelectionOption, index: Int, total: Int) -> String {
        let raw = option.displayName(with: .current).trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.uppercased() == "CC" {
            return "Closed Captions"
        }
        if !isPlaceholderTrackLabel(raw) {
            return raw
        }
        if let lang = localizedLanguageLabel(for: option) {
            return lang
        }
        if option.mediaType == .closedCaption {
            return total <= 1 ? "Closed Captions" : "Closed Captions \(index + 1)"
        }
        return total <= 1 ? "Subtitles" : "Captions Track \(index + 1)"
    }

    private func captionTrackBadges(for option: AVMediaSelectionOption) -> [String] {
        var badges: [String] = []
        if option.mediaType == .closedCaption || option.displayName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "CC" {
            badges.append("CC")
        }
        if option.hasMediaCharacteristic(.transcribesSpokenDialogForAccessibility)
            && option.hasMediaCharacteristic(.describesMusicAndSoundForAccessibility) {
            badges.append("SDH")
        }
        if option.hasMediaCharacteristic(.containsOnlyForcedSubtitles) {
            badges.append("FORCED")
        }
        return badges
    }

    private var activeAudioSummary: String {
        if let selectedAudibleOption,
           let idx = audibleOptions.firstIndex(of: selectedAudibleOption) {
            return formattedAudioTrackTitle(for: selectedAudibleOption, index: idx, total: audibleOptions.count)
        }
        if let first = audibleOptions.first {
            return formattedAudioTrackTitle(for: first, index: 0, total: audibleOptions.count)
        }
        return "Stream Audio"
    }

    private var activeCaptionsSummary: String {
        if let selectedLegibleOption,
           let idx = legibleOptions.firstIndex(of: selectedLegibleOption) {
            return formattedCaptionTrackTitle(for: selectedLegibleOption, index: idx, total: legibleOptions.count)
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
                // Header
                GlassEffectContainer(spacing: 12) {
                    HStack(alignment: .center, spacing: 14) {
                        ZStack {
                            Image(systemName: selectedLegibleOption != nil ? "captions.bubble.fill" : "speaker.wave.2.fill")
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

                // Track Sections
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        // Captions & Subtitles Section
                        VStack(alignment: .leading, spacing: 12) {
                            TVSettingsSectionHeader(
                                title: "Captions & Subtitles",
                                icon: "captions.bubble.fill",
                                statusText: selectedLegibleOption == nil ? "Off" : "On"
                            )

                            let isOffSelected = (selectedLegibleOption == nil)
                            TVSettingsTrackOptionButton(
                                title: "Off",
                                subtitle: legibleOptions.isEmpty ? "No caption tracks detected on stream" : "Hide closed captions and subtitles",
                                icon: "captions.bubble",
                                badges: [],
                                isSelected: isOffSelected
                            ) {
                                if let g = legibleGroup {
                                    player?.currentItem?.select(nil, in: g)
                                }
                                selectedLegibleOption = nil
                            }
                            .focused($focusedSettingsTarget, equals: .captionsOff)

                            ForEach(Array(legibleOptions.enumerated()), id: \.offset) { index, option in
                                let isSelected = (selectedLegibleOption == option)
                                let title = formattedCaptionTrackTitle(for: option, index: index, total: legibleOptions.count)
                                let badges = captionTrackBadges(for: option)

                                TVSettingsTrackOptionButton(
                                    title: title,
                                    subtitle: option.mediaType == .closedCaption ? "Broadcast closed captions" : "Subtitle track",
                                    icon: "captions.bubble.fill",
                                    badges: badges,
                                    isSelected: isSelected
                                ) {
                                    if let g = legibleGroup {
                                        player?.currentItem?.select(option, in: g)
                                        selectedLegibleOption = option
                                    }
                                }
                                .focused($focusedSettingsTarget, equals: .caption(index))
                            }
                        }

                        // Audio Section
                        VStack(alignment: .leading, spacing: 12) {
                            TVSettingsSectionHeader(
                                title: "Audio",
                                icon: "speaker.wave.2.fill",
                                statusText: audibleOptions.count > 1 ? "\(audibleOptions.count) Tracks" : "Active"
                            )

                            if audibleOptions.isEmpty {
                                TVSettingsStaticInfoRow(
                                    title: "Default Stream Audio",
                                    subtitle: "Embedded live broadcast audio",
                                    icon: "waveform",
                                    badge: "ACTIVE"
                                )
                            } else {
                                ForEach(Array(audibleOptions.enumerated()), id: \.offset) { index, option in
                                    let isSelected = (selectedAudibleOption == option) || (selectedAudibleOption == nil && index == 0)
                                    let title = formattedAudioTrackTitle(for: option, index: index, total: audibleOptions.count)
                                    let badges = audioTrackBadges(for: option)

                                    TVSettingsTrackOptionButton(
                                        title: title,
                                        subtitle: audibleOptions.count == 1 ? "Live broadcast audio stream" : nil,
                                        icon: isSelected ? "waveform" : "speaker.wave.2",
                                        badges: badges,
                                        isSelected: isSelected
                                    ) {
                                        if let g = audibleGroup {
                                            player?.currentItem?.select(option, in: g)
                                            selectedAudibleOption = option
                                        }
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
    
    private var overlayControls: some View {
        VStack(spacing: 0) {
            Spacer()
            
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center, spacing: 28) {
                    ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: currentChannel.id)
                        .frame(width: 90, height: 90)
                        .cornerRadius(12)
                    
                    VStack(alignment: .leading, spacing: 6) {
                        Text(appState.currentProgramTitle ?? currentChannel.name)
                            .font(.title2.bold())
                            .foregroundColor(.white)
                            .lineLimit(2)
                            .shadow(radius: 4)
                        
                        if let subtitle = appState.currentProgramSubtitle {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(2)
                                .shadow(radius: 4)
                        } else {
                            Text(appState.currentProgramTitle != nil ? currentChannel.name : "Live TV")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(1)
                                .shadow(radius: 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    
                    Spacer()
                    
                    Button(action: {
                        isPlaying.toggle()
                        isPlaying ? player?.play() : player?.pause()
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
                        Image(systemName: (selectedLegibleOption != nil) ? "captions.bubble.fill" : "captions.bubble")
                            .font(.system(size: 24))
                            .frame(width: 54, height: 54)
                    }
                    .buttonStyle(.card)
                    .focused($focusedTarget, equals: .captions)
                    
                    // Quick Switch drawer toggle (matching iOS channel button function)
                    Button(action: {
                        if showChannelDrawer {
                            closeChannelDrawer(restoreControls: true)
                        } else {
                            openChannelDrawer()
                        }
                    }) {
                        Label("Channels", systemImage: "list.bullet")
                            .font(.callout.bold())
                            .padding(.horizontal, 14)
                            .frame(height: 54)
                    }
                    .buttonStyle(.card)
                    .focused($focusedTarget, equals: .channels)
                    
                    Button(action: {
                        hideControlsTask?.cancel()
                        controlsVisible = false
                        focusedTarget = nil
                        multiViewSession = TVMultiViewSession(
                            channel: currentChannel,
                            program: channelPrograms[currentChannel.id],
                            existingPlayer: player
                        )
                    }) {
                        Label("MultiView", systemImage: "square.grid.2x2")
                            .font(.callout.bold())
                            .padding(.horizontal, 14)
                            .frame(height: 54)
                    }
                    .buttonStyle(.card)
                    .focused($focusedTarget, equals: .multiView)
                    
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
    
    // MARK: - Quick Switch Drawer (Matching iOS DragonetPlayerView)
    
    private var channelSwitchDrawer: some View {
        VStack(spacing: 0) {
            Spacer()
            
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Spacer()
                    Capsule()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 52, height: 6)
                        .glassEffect(.clear, in: .capsule)
                    Spacer()
                }
                .padding(.top, 12)

                GlassEffectContainer(spacing: 16) {
                    HStack(alignment: .center, spacing: 16) {
                        HStack(spacing: 10) {
                            Image(systemName: "rectangle.stack.badge.play")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
                            
                            Text("Quick Switch")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .glassEffect(.clear, in: .capsule)
                        
                        Spacer()
                        
                        Button(action: {
                            closeChannelDrawer(restoreControls: false)
                        }) {
                            Label("Close", systemImage: "xmark")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .focused($focusedDrawerAction, equals: .close)
                    }
                    .frame(maxWidth: .infinity)
                    .focusSection()
                }
                .padding(.horizontal, 36)
                
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 24) {
                            ForEach(channels) { ch in
                                let isCurrent = ch.id == currentChannel.id
                                let prog = channelPrograms[ch.id]
                                let targetImageId = prog?.id ?? ch.id
                                let isRecording = (prog?.timerId != nil || prog?.seriesTimerId != nil)
                                let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
                                let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey
                                let imageURLString = "\(server)/Items/\(targetImageId)/Images/Primary?api_key=\(token)&maxWidth=600&quality=80"
                                let imageURL = URL(string: imageURLString)
                                
                                Button(action: {
                                    switchChannel(to: ch)
                                }) {
                                    ZStack {
                                        CachedAsyncImage(url: imageURL) { phase in
                                            switch phase {
                                            case .success(let img):
                                                img
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fill)
                                            default:
                                                TVQuickSwitchPalette.slateFill
                                            }
                                        }
                                        .frame(width: 260, height: 146)
                                        .clipped()
                                        
                                        LinearGradient(
                                            colors: [.clear, Color.black.opacity(0.55), Color.black.opacity(0.94)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )

                                        if isCurrent || ch.isFavorite {
                                            VStack {
                                                HStack {
                                                    if ch.isFavorite {
                                                        Image(systemName: "star.fill")
                                                            .font(.system(size: 11, weight: .bold))
                                                            .foregroundStyle(TVQuickSwitchPalette.favoriteStarYellow)
                                                            .padding(6)
                                                            .background(Circle().fill(TVQuickSwitchPalette.slateElevatedFill))
                                                            .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                                                    }
                                                    Spacer()
                                                    if isCurrent {
                                                        HStack(spacing: 4) {
                                                            Image(systemName: "checkmark.circle.fill")
                                                                .font(.system(size: 10, weight: .bold))
                                                            Text("PLAYING")
                                                                .font(.system(size: 10, weight: .heavy))
                                                        }
                                                        .foregroundStyle(.white)
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 4)
                                                        .background(
                                                            Capsule().fill(
                                                                LinearGradient(
                                                                    colors: TVQuickSwitchPalette.electricBlueGradient,
                                                                    startPoint: .topLeading,
                                                                    endPoint: .bottomTrailing
                                                                )
                                                            )
                                                        )
                                                        .overlay(
                                                            Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                                                        )
                                                    }
                                                }
                                                .padding(8)
                                                Spacer()
                                            }
                                        }
                                        
                                        VStack {
                                            Spacer()
                                            HStack(spacing: 8) {
                                                ChannelImageView(
                                                    baseUrl: appState.serverURL,
                                                    apiKey: token,
                                                    channelId: ch.id
                                                )
                                                .frame(width: 34, height: 34)
                                                .shadow(color: .black.opacity(0.9), radius: 3)
                                                
                                                VStack(alignment: .leading, spacing: 2) {
                                                    if let progName = prog?.name {
                                                        Text(progName)
                                                            .font(.system(size: 13, weight: .bold))
                                                            .foregroundColor(.white)
                                                            .lineLimit(1)
                                                            .truncationMode(.tail)
                                                    }
                                                    
                                                    HStack(spacing: 4) {
                                                        if let number = ch.number, !number.isEmpty {
                                                            Text(number)
                                                                .font(.system(size: 11, weight: .bold))
                                                                .foregroundColor(TVQuickSwitchPalette.electricBlueBright)
                                                        }
                                                        Text(ch.name)
                                                            .font(.system(size: 11, weight: .semibold))
                                                            .foregroundColor(.white.opacity(0.9))
                                                            .lineLimit(1)
                                                            .truncationMode(.tail)
                                                    }
                                                }
                                                .frame(maxWidth: 160, alignment: .leading)
                                                
                                                Spacer()
                                                
                                                if isRecording {
                                                    Image(systemName: "record.circle")
                                                        .font(.system(size: 15))
                                                        .foregroundStyle(.red)
                                                        .shadow(color: .black.opacity(0.8), radius: 3)
                                                }
                                            }
                                            .padding(8)
                                        }
                                    }
                                    .frame(width: 260, height: 146)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(TVQuickSwitchButtonStyle(isCurrent: isCurrent))
                                .focused($focusedChannelId, equals: ch.id)
                                .id(ch.id)
                            }
                        }
                        .padding(.horizontal, 36)
                        .padding(.vertical, 16)
                    }
                    .frame(height: 190)
                    .contentMargins(.vertical, 0, for: .scrollContent)
                    .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                    .focusSection()
                    .onAppear {
                        let targetId: String? = channels.contains(where: { $0.id == currentChannel.id })
                            ? currentChannel.id
                            : channels.first?.id
                        if let targetId {
                            focusedChannelId = targetId
                        } else {
                            focusedDrawerAction = .close
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            if let targetId {
                                proxy.scrollTo(targetId, anchor: .center)
                                if focusedChannelId == nil && focusedDrawerAction == nil {
                                    focusedChannelId = targetId
                                }
                            }
                        }
                    }
                    .onChange(of: channels.count) { _, _ in
                        guard showChannelDrawer, focusedChannelId == nil else { return }
                        let targetId: String? = channels.contains(where: { $0.id == currentChannel.id })
                            ? currentChannel.id
                            : channels.first?.id
                        if let targetId {
                            proxy.scrollTo(targetId, anchor: .center)
                            focusedChannelId = targetId
                        }
                    }
                }
            }
            .padding(.bottom, 18)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color.black.opacity(0.24))

                    Color.clear
                        .glassEffect(.regular, in: .rect(cornerRadius: 28))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 14)
            .padding(.horizontal, 48)
            .padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
        .focusSection()
    }
    
    @ViewBuilder
    private var scrubberSection: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let width = geo.size.width
                
                ZStack(alignment: .leading) {
                    // Full program track background (Program Start to Finish)
                    Capsule()
                        .fill(Color.white.opacity(0.25))
                        .frame(height: 8)
                    
                    // Progression fill up to current playhead
                    Capsule()
                        .fill(Color.red)
                        .frame(width: max(width * programProgress, 0))
                        .frame(height: 8)
                    
                    // User Stream Start position indicator marker
                    Rectangle()
                        .fill(Color.blue)
                        .frame(width: 3, height: 16)
                        .cornerRadius(1.5)
                        .offset(x: max((width * userStreamStartProgress) - 1.5, 0))
                    
                    // Current playhead scrubber handle
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 4, height: 24)
                        .cornerRadius(2)
                        .offset(x: max((width * programProgress) - 2, 0))
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 14).fill(focusedTarget == .scrubber ? Color.white.opacity(0.2) : Color.clear))
            .focusable()
            .focused($focusedTarget, equals: .scrubber)
            .onMoveCommand { handleScrub(direction: $0) }
            
            HStack {
                // Program Start Time
                Text(formattedClockTime(programStartDate))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
                
                Spacer()
                
                // Current User Time & LIVE / PAST Status Badge
                HStack(spacing: 8) {
                    Text(formattedClockTime(currentAbsoluteDate))
                        .font(.caption.bold())
                        .foregroundColor(.white)
                    
                    if isAtLiveEdge {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                            Text("LIVE")
                                .font(.caption2.bold())
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.red))
                    } else {
                        Button(action: {
                            goToLive()
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "backward.end.alt.fill")
                                    .font(.system(size: 9, weight: .bold))
                                Text("PAST • GO LIVE")
                                    .font(.caption2.bold())
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.gray))
                        }
                        .buttonStyle(TVClearButtonStyle())
                    }
                }
                
                Spacer()
                
                // Program End Time
                Text(formattedClockTime(programEndDate))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.75))
            }
        }
    }
    
    private func handleScrub(direction: MoveCommandDirection) {
        guard let item = player?.currentItem else { return }
        
        let seekableStart: Double
        let seekableEnd: Double
        if let last = item.seekableTimeRanges.last?.timeRangeValue {
            seekableStart = last.start.seconds
            seekableEnd = last.end.seconds
        } else {
            seekableStart = 0
            seekableEnd = durationSeconds > 0 ? durationSeconds : max(0, Date().timeIntervalSince(streamStartAbsoluteDate))
        }
        
        guard seekableEnd > seekableStart else { return }
        
        let step: Double = 15
        let base = scrubPreviewSeconds ?? (item.currentTime().seconds.isFinite ? item.currentTime().seconds : currentSeconds)
        
        let newValue: Double
        switch direction {
        case .left: newValue = max(seekableStart, base - step)
        case .right: newValue = min(seekableEnd, base + step)
        default: return
        }

        isScrubbing = true
        scrubPreviewSeconds = newValue
        resetHideTimer()

        // Mark as PAST if user scrubs back more than 10 seconds behind live edge
        if seekableEnd - newValue > 10 {
            isAtLiveEdge = false
        } else {
            isAtLiveEdge = true
        }

        scrubCommitTask?.cancel()
        scrubCommitTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let player = player else { return }
            let target = CMTime(seconds: newValue, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                Task { @MainActor in
                    self.currentSeconds = newValue
                    self.scrubPreviewSeconds = nil
                    self.isScrubbing = false
                    self.checkLiveEdge()
                }
            }
        }
    }

    private func goToLive() {
        withAnimation {
            isAtLiveEdge = true
            scrubPreviewSeconds = nil
            isScrubbing = false
        }
        if let item = player?.currentItem, let last = item.seekableTimeRanges.last?.timeRangeValue {
            let liveTarget = last.end
            player?.seek(to: liveTarget, toleranceBefore: .zero, toleranceAfter: .zero)
        } else if let player = player {
            let maxSeekable = durationSeconds > 0 ? durationSeconds : max(0, Date().timeIntervalSince(streamStartAbsoluteDate))
            let target = CMTime(seconds: maxSeekable, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        resetHideTimer()
    }
    
    private func formattedClockTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    private var bufferImageOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            let effectiveProg = channelPrograms[currentChannel.id]
            let targetId = effectiveProg?.id ?? appState.currentProgramId ?? currentChannel.id
            let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
            let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey
            
            if !server.isEmpty {
                let cachedThumbnailURL = "\(server)/Items/\(targetId)/Images/Primary?api_key=\(token)&maxWidth=500&quality=80"
                let highResBackdropURL = "\(server)/Items/\(targetId)/Images/Primary?api_key=\(token)&maxWidth=1920&quality=85"
                
                ZStack {
                    // Full Screen Buffer Backdrop
                    CachedAsyncImage(url: URL(string: highResBackdropURL)) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                                .overlay(Color.black.opacity(0.4))
                        default:
                            CachedAsyncImage(url: URL(string: cachedThumbnailURL)) { thumbPhase in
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
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    
                    // Centered Program Image if available, otherwise Channel Logo
                    if let progId = effectiveProg?.id ?? appState.currentProgramId {
                        let progImgURL = "\(server)/Items/\(progId)/Images/Primary?api_key=\(token)&maxWidth=800&quality=90"
                        CachedAsyncImage(url: URL(string: progImgURL)) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .cornerRadius(16)
                                    .shadow(color: .black.opacity(0.9), radius: 24, x: 0, y: 10)
                            default:
                                ChannelImageView(
                                    baseUrl: appState.serverURL,
                                    apiKey: token,
                                    channelId: currentChannel.id
                                )
                                .frame(maxWidth: 220, maxHeight: 220)
                                .aspectRatio(contentMode: .fit)
                                .shadow(color: .black.opacity(0.9), radius: 20)
                            }
                        }
                    } else {
                        ChannelImageView(
                            baseUrl: appState.serverURL,
                            apiKey: token,
                            channelId: currentChannel.id
                        )
                        .frame(maxWidth: 220, maxHeight: 220)
                        .aspectRatio(contentMode: .fit)
                        .shadow(color: .black.opacity(0.9), radius: 20)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
            }
        }
    }

    private func fetchChannelsAndPrograms() async {
        if channels.isEmpty {
            await fetchChannels()
        }
        await fetchAiringPrograms()
    }

    private func fetchChannels() async {
        guard !appState.serverURL.isEmpty else { return }
        let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey
        
        var comps = URLComponents(string: "\(server)/LiveTv/Channels")
        comps?.queryItems = [
            URLQueryItem(name: "Limit", value: "500"),
            URLQueryItem(name: "StartIndex", value: "0"),
            URLQueryItem(name: "EnableImages", value: "true"),
            URLQueryItem(name: "EnableUserData", value: "true")
        ]
        if !appState.userID.isEmpty {
            comps?.queryItems?.append(URLQueryItem(name: "UserId", value: appState.userID))
        }
        guard let url = comps?.url else { return }
        
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-Emby-Token")
            req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization")
        }
        
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
            var list: [JFChannel] = []
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = obj["Items"] as? [[String: Any]] {
                for item in items {
                    if let ch = JFChannel(json: item) { list.append(ch) }
                }
            }
            if !list.isEmpty {
                await MainActor.run {
                    self.channels = list.sorted()
                }
            }
        } catch {
            print("Failed to fetch channels in TVDragonetPlayerView: \(error)")
        }
    }

    private func fetchAiringPrograms() async {
        guard !appState.serverURL.isEmpty else { return }
        let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey
        
        var comps = URLComponents(string: "\(server)/LiveTv/Programs")
        comps?.queryItems = [
            URLQueryItem(name: "IsAiring", value: "true"),
            URLQueryItem(name: "Limit", value: "500"),
            URLQueryItem(name: "fields", value: "Overview,OfficialRating,Genres,SeriesName,EpisodeTitle,RunTimeTicks,ParentIndexNumber,IndexNumber,ChannelId,ProgramId,TimerId,SeriesTimerId,PrimaryImageAspectRatio")
        ]
        if !appState.userID.isEmpty {
            comps?.queryItems?.append(URLQueryItem(name: "userId", value: appState.userID))
        }
        guard let url = comps?.url else { return }
        var req = URLRequest(url: url)
        if !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-Emby-Token")
            req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization")
        }
        
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse, http.statusCode == 200,
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let items = (root["Items"] ?? root["items"]) as? [[String: Any]] {
            var progMap: [String: JFProgram] = [:]
            for dict in items {
                if let p = JFProgram(json: dict), let cid = p.channelId {
                    progMap[cid] = p
                }
            }
            await MainActor.run {
                self.channelPrograms = progMap
            }
        }
    }

    private func errorStateView(_ error: String) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 64)).foregroundColor(.red)
            Text("Playback Failed").font(.title2).foregroundColor(.white).bold()
            Text(error).foregroundColor(.gray).multilineTextAlignment(.center)
        }
    }
    
    private var loadingStateView: some View {
        ZStack {
            bufferImageOverlay
                .allowsHitTesting(false)
            
            VStack(spacing: 24) {
                ProgressView().scaleEffect(2.2).tint(.white)
            }
        }
    }
}

// MARK: - High-Contrast tvOS Quick Switch & MultiView Color Palette

enum TVQuickSwitchPalette {
    // Rich dark surfaces so text/icons stay legible over bright live TV feeds
    static let drawerScrimFill = Color(red: 0.05, green: 0.08, blue: 0.14).opacity(0.86)
    static let slateFill = Color(red: 0.11, green: 0.15, blue: 0.24).opacity(0.94)
    static let slateElevatedFill = Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.92)
    static let focusedInk = Color(red: 0.06, green: 0.08, blue: 0.13)

    // Vibrant semantic accents (never relying on white AccentColor)
    static let electricBlueBright = Color(red: 0.24, green: 0.72, blue: 1.0)
    static let electricBlueGradient: [Color] = [
        Color(red: 0.13, green: 0.50, blue: 0.96),
        Color(red: 0.08, green: 0.33, blue: 0.78)
    ]

    static let emeraldBright = Color(red: 0.24, green: 0.84, blue: 0.54)
    static let emeraldGradient: [Color] = [
        Color(red: 0.10, green: 0.60, blue: 0.37),
        Color(red: 0.06, green: 0.42, blue: 0.25)
    ]

    static let amberBright = Color(red: 0.98, green: 0.66, blue: 0.18)
    static let amberGradient: [Color] = [
        Color(red: 0.85, green: 0.45, blue: 0.07),
        Color(red: 0.64, green: 0.29, blue: 0.04)
    ]

    static let indigoGradient: [Color] = [
        Color(red: 0.42, green: 0.34, blue: 0.92),
        Color(red: 0.27, green: 0.20, blue: 0.72)
    ]

    static let crimsonGradient: [Color] = [
        Color(red: 0.74, green: 0.19, blue: 0.25),
        Color(red: 0.52, green: 0.11, blue: 0.16)
    ]

    static let favoriteStarYellow = Color(red: 1.0, green: 0.80, blue: 0.18)
}

enum TVPlayerPillRole: Equatable {
    case neutral
    case selectedBlue
    case emerald
    case amber
    case indigo
    case destructive
}

/// High-contrast tvOS capsule pill button style.
/// - Focused: pure white capsule with dark ink text/icon and outer glow (unmistakable focus).
/// - Unfocused semantic/selected: rich colored gradient capsule with crisp white text/icon.
/// - Unfocused neutral: deep slate capsule with subtle white border and white text/icon.
struct TVPlayerPillButtonStyle: ButtonStyle {
    var role: TVPlayerPillRole = .neutral
    var isCompactIconOnly: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        TVPlayerPillButtonBody(
            configuration: configuration,
            role: role,
            isCompactIconOnly: isCompactIconOnly
        )
    }

    private struct TVPlayerPillButtonBody: View {
        let configuration: Configuration
        let role: TVPlayerPillRole
        let isCompactIconOnly: Bool
        @Environment(\.isFocused) private var isFocused

        private var pillGlass: Glass {
            if isFocused {
                return .regular.tint(.white).interactive()
            }
            switch role {
            case .neutral:
                return .regular.tint(Color.black.opacity(0.18)).interactive()
            case .selectedBlue:
                return .regular.tint(TVQuickSwitchPalette.electricBlueGradient[0].opacity(0.62)).interactive()
            case .emerald:
                return .regular.tint(TVQuickSwitchPalette.emeraldGradient[0].opacity(0.62)).interactive()
            case .amber:
                return .regular.tint(TVQuickSwitchPalette.amberGradient[0].opacity(0.65)).interactive()
            case .indigo:
                return .regular.tint(TVQuickSwitchPalette.indigoGradient[0].opacity(0.62)).interactive()
            case .destructive:
                return .regular.tint(TVQuickSwitchPalette.crimsonGradient[0].opacity(0.65)).interactive()
            }
        }

        private var borderStroke: Color {
            if isFocused {
                return .white
            }
            switch role {
            case .neutral:
                return Color.white.opacity(0.26)
            case .selectedBlue, .emerald, .amber, .indigo, .destructive:
                return Color.white.opacity(0.44)
            }
        }

        private var glowColor: Color {
            if isFocused {
                return Color.white.opacity(0.38)
            }
            switch role {
            case .selectedBlue:
                return TVQuickSwitchPalette.electricBlueBright.opacity(0.28)
            case .emerald:
                return TVQuickSwitchPalette.emeraldBright.opacity(0.24)
            case .amber:
                return TVQuickSwitchPalette.amberBright.opacity(0.26)
            default:
                return Color.black.opacity(0.38)
            }
        }

        var body: some View {
            configuration.label
                .font(.subheadline.weight(isFocused || role != .neutral ? .bold : .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isFocused ? TVQuickSwitchPalette.focusedInk : Color.white)
                .padding(.horizontal, isCompactIconOnly ? 15 : 18)
                .padding(.vertical, 11)
                .background {
                    if isFocused {
                        Capsule()
                            .fill(Color.white.opacity(0.92))
                    }
                }
                .glassEffect(pillGlass, in: .capsule)
                .overlay(
                    Capsule()
                        .strokeBorder(borderStroke, lineWidth: isFocused ? 2 : 1)
                )
                .scaleEffect(isFocused ? 1.05 : (configuration.isPressed ? 0.96 : 1.0))
                .shadow(color: glowColor, radius: isFocused ? 14 : 6, x: 0, y: isFocused ? 5 : 2)
                .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isFocused)
        }
    }
}

// MARK: - TV Quick Switch Button Style

struct TVQuickSwitchButtonStyle: ButtonStyle {
    let isCurrent: Bool

    func makeBody(configuration: Configuration) -> some View {
        TVQuickSwitchButtonBody(configuration: configuration, isCurrent: isCurrent)
    }

    private struct TVQuickSwitchButtonBody: View {
        let configuration: Configuration
        let isCurrent: Bool
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            isFocused
                                ? Color.white
                                : (isCurrent ? TVQuickSwitchPalette.electricBlueBright : Color.white.opacity(0.24)),
                            lineWidth: isFocused ? 4 : (isCurrent ? 3 : 1.5)
                        )
                )
                .scaleEffect(isFocused ? 1.07 : (configuration.isPressed ? 0.96 : 1.0))
                .shadow(
                    color: isFocused
                        ? Color.white.opacity(0.42)
                        : (isCurrent ? TVQuickSwitchPalette.electricBlueBright.opacity(0.38) : Color.black.opacity(0.42)),
                    radius: isFocused ? 14 : 7,
                    x: 0,
                    y: isFocused ? 6 : 3
                )
                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isFocused)
        }
    }
}

// MARK: - Shared tvOS Audio & Captions Inspector Components

struct TVSettingsSectionHeader: View {
    let title: String
    let icon: String
    var statusText: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)

            Text(title.uppercased())
                .font(.system(size: 13, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.75))

            Spacer()

            if let statusText, !statusText.isEmpty {
                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            }
        }
        .padding(.horizontal, 4)
    }
}

struct TVSettingsStaticInfoRow: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(TVQuickSwitchPalette.electricBlueBright.opacity(0.20))
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.callout.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(TVQuickSwitchPalette.electricBlueBright.opacity(0.16)))
                            .overlay(Capsule().strokeBorder(TVQuickSwitchPalette.electricBlueBright.opacity(0.45), lineWidth: 1))
                    }
                }

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 10)

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            TVQuickSwitchPalette.electricBlueGradient[0].opacity(0.28),
                            TVQuickSwitchPalette.electricBlueGradient[1].opacity(0.20)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(TVQuickSwitchPalette.electricBlueBright.opacity(0.50), lineWidth: 1.5)
        )
    }
}

struct TVSettingsTrackOptionButton: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    var badges: [String] = []
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            EmptyView()
        }
        .buttonStyle(
            TVSettingsTrackRowStyle(
                title: title,
                subtitle: subtitle,
                icon: icon,
                badges: badges,
                isSelected: isSelected
            )
        )
    }

    private struct TVSettingsTrackRowStyle: ButtonStyle {
        let title: String
        let subtitle: String?
        let icon: String
        let badges: [String]
        let isSelected: Bool

        func makeBody(configuration: Configuration) -> some View {
            TVSettingsTrackRowBody(
                configuration: configuration,
                title: title,
                subtitle: subtitle,
                icon: icon,
                badges: badges,
                isSelected: isSelected
            )
        }

        private struct TVSettingsTrackRowBody: View {
            let configuration: Configuration
            let title: String
            let subtitle: String?
            let icon: String
            let badges: [String]
            let isSelected: Bool
            @Environment(\.isFocused) private var isFocused

            private var iconBackground: Color {
                if isFocused {
                    return TVQuickSwitchPalette.electricBlueGradient[0].opacity(0.16)
                }
                if isSelected {
                    return TVQuickSwitchPalette.electricBlueBright.opacity(0.22)
                }
                return Color.white.opacity(0.09)
            }

            private var iconForeground: Color {
                if isFocused {
                    return TVQuickSwitchPalette.electricBlueGradient[1]
                }
                if isSelected {
                    return TVQuickSwitchPalette.electricBlueBright
                }
                return Color.white.opacity(0.80)
            }

            private var borderStroke: Color {
                if isFocused {
                    return .white
                }
                if isSelected {
                    return TVQuickSwitchPalette.electricBlueBright.opacity(0.62)
                }
                return Color.white.opacity(0.14)
            }

            var body: some View {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(iconBackground)

                        Image(systemName: icon)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(iconForeground)
                    }
                    .frame(width: 38, height: 38)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(title)
                                .font(.callout.weight(isFocused || isSelected ? .bold : .semibold))
                                .foregroundStyle(isFocused ? TVQuickSwitchPalette.focusedInk : Color.white)
                                .lineLimit(1)

                            ForEach(badges, id: \.self) { badge in
                                Text(badge)
                                    .font(.system(size: 10, weight: .heavy))
                                    .foregroundStyle(
                                        isFocused
                                            ? TVQuickSwitchPalette.electricBlueGradient[1]
                                            : TVQuickSwitchPalette.electricBlueBright
                                    )
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(
                                            isFocused
                                                ? TVQuickSwitchPalette.electricBlueGradient[0].opacity(0.15)
                                                : TVQuickSwitchPalette.electricBlueBright.opacity(0.18)
                                        )
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(
                                            isFocused
                                                ? TVQuickSwitchPalette.electricBlueGradient[1].opacity(0.35)
                                                : TVQuickSwitchPalette.electricBlueBright.opacity(0.42),
                                            lineWidth: 1
                                        )
                                    )
                            }
                        }

                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(
                                    isFocused
                                        ? TVQuickSwitchPalette.focusedInk.opacity(0.66)
                                        : Color.white.opacity(0.62)
                                )
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 10)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(
                                isFocused
                                    ? TVQuickSwitchPalette.electricBlueGradient[0]
                                    : TVQuickSwitchPalette.electricBlueBright
                            )
                    } else {
                        Circle()
                            .strokeBorder(
                                isFocused
                                    ? TVQuickSwitchPalette.focusedInk.opacity(0.26)
                                    : Color.white.opacity(0.22),
                                lineWidth: 1.5
                            )
                            .frame(width: 20, height: 20)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if isFocused {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.96))
                    } else if isSelected {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        TVQuickSwitchPalette.electricBlueGradient[0].opacity(0.34),
                                        TVQuickSwitchPalette.electricBlueGradient[1].opacity(0.24)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(borderStroke, lineWidth: isFocused ? 2 : (isSelected ? 1.5 : 1))
                )
                .scaleEffect(isFocused ? 1.025 : (configuration.isPressed ? 0.98 : 1.0))
                .shadow(
                    color: isFocused
                        ? Color.white.opacity(0.32)
                        : (isSelected ? TVQuickSwitchPalette.electricBlueBright.opacity(0.20) : Color.black.opacity(0.24)),
                    radius: isFocused ? 12 : 6,
                    x: 0,
                    y: isFocused ? 4 : 2
                )
                .animation(.spring(response: 0.22, dampingFraction: 0.80), value: isFocused)
            }
        }
    }
}

struct JFItemsResponse: Decodable {
    let Items: [JFItemDto]
}

struct TVLiveChannelPickerView: View {
    @ObservedObject var appState: AppState
    var excludedChannelIds: Set<String> = []
    var initialChannels: [JFChannel] = []
    var channelPrograms: [String: JFProgram] = [:]
    var title: String = "Select Channel"
    var onSelect: (JFChannel) -> Void

    @State private var channels: [JFChannel] = []
    @State private var programs: [String: JFProgram] = [:]
    @State private var isLoading = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let authToken = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey
        let visibleChannels = channels.filter { !excludedChannelIds.contains($0.id) }

        NavigationStack {
            Group {
                if isLoading && visibleChannels.isEmpty {
                    ProgressView().scaleEffect(1.5)
                } else if visibleChannels.isEmpty {
                    ContentUnavailableView(
                        "No Available Channels",
                        systemImage: "tv.slash",
                        description: Text("All available channels are already active in MultiView.")
                    )
                } else {
                    List(visibleChannels) { ch in
                        let prog = programs[ch.id]
                        Button {
                            onSelect(ch)
                            dismiss()
                        } label: {
                            HStack(spacing: 18) {
                                ChannelImageView(baseUrl: appState.serverURL, apiKey: authToken, channelId: ch.id)
                                    .frame(width: 72, height: 48)
                                    .cornerRadius(8)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        if let num = ch.number, !num.isEmpty {
                                            Text(num)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(ch.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        if ch.isFavorite {
                                            Image(systemName: "star.fill")
                                                .font(.caption)
                                                .foregroundStyle(.yellow)
                                        }
                                    }

                                    if let progName = prog?.name, !progName.isEmpty {
                                        Text(progName)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .task {
                if !initialChannels.isEmpty {
                    self.channels = initialChannels
                    self.programs = channelPrograms
                    self.isLoading = false
                }
                await fetchChannelsAndProgramsIfNeeded()
            }
        }
    }

    private func fetchChannelsAndProgramsIfNeeded() async {
        guard !appState.serverURL.isEmpty else {
            isLoading = false
            return
        }
        let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey

        if channels.isEmpty {
            var comps = URLComponents(string: "\(server)/LiveTv/Channels")
            var queryItems: [URLQueryItem] = [
                URLQueryItem(name: "Limit", value: "500"),
                URLQueryItem(name: "EnableImages", value: "true"),
                URLQueryItem(name: "EnableUserData", value: "true")
            ]
            if !appState.userID.isEmpty {
                queryItems.append(URLQueryItem(name: "UserId", value: appState.userID))
            }
            comps?.queryItems = queryItems

            if let url = comps?.url {
                var req = URLRequest(url: url)
                if !token.isEmpty {
                    req.setValue(token, forHTTPHeaderField: "X-Emby-Token")
                    req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization")
                }
                if let (data, _) = try? await URLSession.shared.data(for: req),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let items = (obj["Items"] ?? obj["items"]) as? [[String: Any]] {
                    let parsed = items.compactMap { JFChannel(json: $0) }.sorted()
                    self.channels = parsed
                }
            }
        }

        if programs.isEmpty {
            var progComps = URLComponents(string: "\(server)/LiveTv/Programs")
            var queryItems: [URLQueryItem] = [
                URLQueryItem(name: "IsAiring", value: "true"),
                URLQueryItem(name: "Limit", value: "500"),
                URLQueryItem(name: "fields", value: "Overview,SeriesName,EpisodeTitle,ChannelId,ProgramId,TimerId,SeriesTimerId,PrimaryImageAspectRatio")
            ]
            if !appState.userID.isEmpty {
                queryItems.append(URLQueryItem(name: "userId", value: appState.userID))
            }
            progComps?.queryItems = queryItems

            if let url = progComps?.url {
                var req = URLRequest(url: url)
                if !token.isEmpty {
                    req.setValue(token, forHTTPHeaderField: "X-Emby-Token")
                    req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization")
                }
                if let (data, _) = try? await URLSession.shared.data(for: req),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let items = (obj["Items"] ?? obj["items"]) as? [[String: Any]] {
                    var map: [String: JFProgram] = [:]
                    for dict in items {
                        if let prog = JFProgram(json: dict), let cid = prog.channelId {
                            map[cid] = prog
                        }
                    }
                    self.programs = map
                }
            }
        }

        self.isLoading = false
    }
}

/// A button style that does not render the tvOS system focus platter or background.
struct TVClearButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

// MARK: - Redesigned tvOS MultiView Layout Engine & Types

enum TVMultiViewLayoutMode: String, CaseIterable, Identifiable, Equatable {
    case grid
    case primarySide
    case primaryBottom
    case pipOverlay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid: return "Grid"
        case .primarySide: return "Side Rail"
        case .primaryBottom: return "Cinema Dock"
        case .pipOverlay: return "PiP Stack"
        }
    }

    var icon: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .primarySide: return "sidebar.trailing"
        case .primaryBottom: return "menubar.dock.rectangle"
        case .pipOverlay: return "pip"
        }
    }

    var usesPrimaryStage: Bool {
        self != .grid
    }
}

enum TVMultiViewDrawerMode: Equatable {
    case add
    case replace(UUID)
}

enum TVMultiViewChannelFilter: String, CaseIterable, Identifiable, Hashable {
    case all = "All"
    case favorites = "Favorites"
    case sports = "Sports"
    case news = "News"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .all: return "sparkles.tv"
        case .favorites: return "star.fill"
        case .sports: return "sportscourt.fill"
        case .news: return "newspaper.fill"
        }
    }
}

enum TVMultiViewFocusTarget: Hashable {
    case topWakeStrip
    case bottomWakeStrip
    case tile(UUID)
    case layout(TVMultiViewLayoutMode)
    case addChannel
    case swapChannel
    case audioMode
    case removeStream
    case exitFullScreen
    case drawerModeToggle
    case drawerFilter(TVMultiViewChannelFilter)
    case drawerClose
    case drawerCard(String)
}

nonisolated private struct TVMultiViewStreamIDKey: LayoutValueKey {
    static let defaultValue: UUID? = nil
}

/// Custom 16:9-aware stage layout that positions all active stream tiles across Grid,
/// Side Rail, Cinema Dock, and PiP Stack modes without ever unmounting AVPlayerLayers.
struct TVMultiViewStageLayout: Layout {
    let mode: TVMultiViewLayoutMode
    let orderedIds: [UUID]
    let primaryId: UUID?
    let topInset: CGFloat
    let bottomInset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(
            width: proposal.width ?? 1920,
            height: proposal.height ?? 1080
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = computeFrames(in: bounds)
        for subview in subviews {
            if let streamId = subview[TVMultiViewStreamIDKey.self],
               let rect = frames[streamId] {
                subview.place(
                    at: CGPoint(x: rect.midX, y: rect.midY),
                    anchor: .center,
                    proposal: ProposedViewSize(width: rect.width, height: rect.height)
                )
            } else {
                subview.place(
                    at: CGPoint(x: bounds.midX, y: bounds.midY),
                    anchor: .center,
                    proposal: ProposedViewSize(width: 0, height: 0)
                )
            }
        }
    }

    private func fit16x9(maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        guard maxWidth > 0, maxHeight > 0 else { return CGSize(width: 1, height: 1) }
        let widthFromHeight = maxHeight * (16.0 / 9.0)
        let width = min(maxWidth, widthFromHeight)
        let height = width * (9.0 / 16.0)
        return CGSize(width: max(width, 1), height: max(height, 1))
    }

    private func computeFrames(in bounds: CGRect) -> [UUID: CGRect] {
        guard !orderedIds.isEmpty else { return [:] }

        let horizontalPad: CGFloat = 52
        let gap: CGFloat = 14
        let area = CGRect(
            x: bounds.minX + horizontalPad,
            y: bounds.minY + topInset,
            width: max(bounds.width - horizontalPad * 2, 1),
            height: max(bounds.height - topInset - bottomInset, 1)
        )

        if orderedIds.count == 1 {
            let singleId = orderedIds[0]
            let size = fit16x9(maxWidth: area.width, maxHeight: area.height)
            let rect = CGRect(
                x: area.midX - size.width / 2,
                y: area.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
            return [singleId: rect]
        }

        let resolvedPrimary = (primaryId.flatMap { orderedIds.contains($0) ? $0 : nil }) ?? orderedIds[0]
        let secondaries = orderedIds.filter { $0 != resolvedPrimary }

        switch mode {
        case .grid:
            return computeGridFrames(in: area, gap: gap)
        case .primarySide:
            return computePrimarySideFrames(in: area, primary: resolvedPrimary, secondaries: secondaries, gap: gap)
        case .primaryBottom:
            return computePrimaryBottomFrames(in: area, primary: resolvedPrimary, secondaries: secondaries, gap: gap)
        case .pipOverlay:
            return computePiPFrames(in: bounds, safeArea: area, primary: resolvedPrimary, secondaries: secondaries, gap: 12)
        }
    }

    private func computeGridFrames(in area: CGRect, gap: CGFloat) -> [UUID: CGRect] {
        let count = orderedIds.count
        let rowCounts: [Int]
        switch count {
        case 1: rowCounts = [1]
        case 2: rowCounts = [2]
        case 3: rowCounts = [2, 1]
        case 4: rowCounts = [2, 2]
        case 5: rowCounts = [3, 2]
        default: rowCounts = [3, min(count - 3, 3)]
        }

        let rows = rowCounts.count
        let maxCols = rowCounts.max() ?? 1
        let maxCellW = (area.width - CGFloat(maxCols - 1) * gap) / CGFloat(maxCols)
        let maxCellH = (area.height - CGFloat(rows - 1) * gap) / CGFloat(rows)
        let cell = fit16x9(maxWidth: maxCellW, maxHeight: maxCellH)

        let totalH = CGFloat(rows) * cell.height + CGFloat(rows - 1) * gap
        var currentY = area.midY - totalH / 2
        var result: [UUID: CGRect] = [:]
        var streamIndex = 0

        for colsInRow in rowCounts {
            let rowW = CGFloat(colsInRow) * cell.width + CGFloat(colsInRow - 1) * gap
            var currentX = area.midX - rowW / 2
            for _ in 0..<colsInRow {
                guard streamIndex < orderedIds.count else { break }
                result[orderedIds[streamIndex]] = CGRect(
                    x: currentX,
                    y: currentY,
                    width: cell.width,
                    height: cell.height
                )
                currentX += cell.width + gap
                streamIndex += 1
            }
            currentY += cell.height + gap
        }
        return result
    }

    private func computePrimarySideFrames(
        in area: CGRect,
        primary: UUID,
        secondaries: [UUID],
        gap: CGFloat
    ) -> [UUID: CGRect] {
        let n = secondaries.count

        // Broadcast L-Wrap for 1 Primary + 5 Secondary streams (3x3 16:9 grid where Primary spans 2x2 top-left)
        if n >= 5 {
            let unitSize = fit16x9(
                maxWidth: (area.width - 2 * gap) / 3,
                maxHeight: (area.height - 2 * gap) / 3
            )
            let totalW = unitSize.width * 3 + gap * 2
            let totalH = unitSize.height * 3 + gap * 2
            let originX = area.midX - totalW / 2
            let originY = area.midY - totalH / 2

            var result: [UUID: CGRect] = [:]
            let primaryW = unitSize.width * 2 + gap
            let primaryH = unitSize.height * 2 + gap
            result[primary] = CGRect(x: originX, y: originY, width: primaryW, height: primaryH)

            // 2 right-rail slots next to Primary
            let rightX = originX + primaryW + gap
            for row in 0..<2 where row < secondaries.count {
                result[secondaries[row]] = CGRect(
                    x: rightX,
                    y: originY + CGFloat(row) * (unitSize.height + gap),
                    width: unitSize.width,
                    height: unitSize.height
                )
            }

            // Remaining 3 bottom-row slots beneath Primary & right rail
            let bottomY = originY + primaryH + gap
            let bottomStreams = Array(secondaries.dropFirst(2).prefix(3))
            let bottomRowW = CGFloat(bottomStreams.count) * unitSize.width + CGFloat(max(bottomStreams.count - 1, 0)) * gap
            var bottomX = originX + (totalW - bottomRowW) / 2
            for secId in bottomStreams {
                result[secId] = CGRect(
                    x: bottomX,
                    y: bottomY,
                    width: unitSize.width,
                    height: unitSize.height
                )
                bottomX += unitSize.width + gap
            }
            return result
        }

        // Standard Left Hero Primary + Right Vertical Rail (for 1 to 4 secondary streams)
        let sideWidthShare: CGFloat
        switch n {
        case 1: sideWidthShare = 0.29
        case 2: sideWidthShare = 0.332
        case 3: sideWidthShare = 0.255
        default: sideWidthShare = 0.238
        }

        let availW = max(area.width - gap, 1)
        let sideMaxH = (area.height - CGFloat(max(n - 1, 0)) * gap) / CGFloat(max(n, 1))
        let sideSize = fit16x9(maxWidth: availW * sideWidthShare, maxHeight: sideMaxH)
        let primarySize = fit16x9(maxWidth: availW - sideSize.width, maxHeight: area.height)

        let combinedW = primarySize.width + gap + sideSize.width
        let startX = area.midX - combinedW / 2

        var result: [UUID: CGRect] = [:]
        result[primary] = CGRect(
            x: startX,
            y: area.midY - primarySize.height / 2,
            width: primarySize.width,
            height: primarySize.height
        )

        let stackH = CGFloat(n) * sideSize.height + CGFloat(max(n - 1, 0)) * gap
        var sideY = area.midY - stackH / 2
        let sideX = startX + primarySize.width + gap

        for secId in secondaries {
            result[secId] = CGRect(
                x: sideX,
                y: sideY,
                width: sideSize.width,
                height: sideSize.height
            )
            sideY += sideSize.height + gap
        }
        return result
    }

    private func computePrimaryBottomFrames(
        in area: CGRect,
        primary: UUID,
        secondaries: [UUID],
        gap: CGFloat
    ) -> [UUID: CGRect] {
        let n = secondaries.count
        let dockHeightShare: CGFloat = n <= 2 ? 0.30 : (n == 3 ? 0.26 : 0.23)
        let dockMaxW = (area.width - CGFloat(max(n - 1, 0)) * gap) / CGFloat(max(n, 1))
        let dockSize = fit16x9(maxWidth: dockMaxW, maxHeight: area.height * dockHeightShare)

        let primaryMaxH = max(area.height - gap - dockSize.height, 1)
        let primarySize = fit16x9(maxWidth: area.width, maxHeight: primaryMaxH)

        let totalH = primarySize.height + gap + dockSize.height
        let topY = area.midY - totalH / 2

        var result: [UUID: CGRect] = [:]
        result[primary] = CGRect(
            x: area.midX - primarySize.width / 2,
            y: topY,
            width: primarySize.width,
            height: primarySize.height
        )

        let dockRowW = CGFloat(n) * dockSize.width + CGFloat(max(n - 1, 0)) * gap
        var dockX = area.midX - dockRowW / 2
        let dockY = topY + primarySize.height + gap

        for secId in secondaries {
            result[secId] = CGRect(
                x: dockX,
                y: dockY,
                width: dockSize.width,
                height: dockSize.height
            )
            dockX += dockSize.width + gap
        }
        return result
    }

    private func computePiPFrames(
        in bounds: CGRect,
        safeArea: CGRect,
        primary: UUID,
        secondaries: [UUID],
        gap: CGFloat
    ) -> [UUID: CGRect] {
        var result: [UUID: CGRect] = [:]
        // Primary fills full stage bounds cleanly; internal HUD & focus ring inset to safeArea
        result[primary] = bounds

        let n = secondaries.count
        guard n > 0 else { return result }

        let maxPipHeight = min(192, (safeArea.height - CGFloat(max(n - 1, 0)) * gap) / CGFloat(n))
        let pipSize = fit16x9(maxWidth: 342, maxHeight: maxPipHeight)
        let stackH = CGFloat(n) * pipSize.height + CGFloat(max(n - 1, 0)) * gap
        let pipX = safeArea.maxX - pipSize.width
        var pipY = max(safeArea.minY, min(safeArea.midY - stackH / 2, safeArea.maxY - stackH))

        for secId in secondaries {
            result[secId] = CGRect(
                x: pipX,
                y: pipY,
                width: pipSize.width,
                height: pipSize.height
            )
            pipY += pipSize.height + gap
        }
        return result
    }
}

// MARK: - Redesigned MultiView State & ViewModel

@MainActor
final class TVMultiViewModel: ObservableObject {
    struct StreamItem: Identifiable {
        let id: UUID
        var player: AVPlayer?
        var channel: JFChannel
        var program: JFProgram?
        var playSessionId: String?
        var isAdoptedFromParent: Bool
        var isLoading: Bool
        var hasRenderedVideo: Bool
        var isBuffering: Bool
        var errorMessage: String?
        var loadGeneration: UUID
        var lastObservedSeconds: Double
        var recoveryAttempted: Bool
    }

    let maxStreams = 6

    @Published var activeStreams: [StreamItem] = []
    @Published var layoutMode: TVMultiViewLayoutMode = .grid
    @Published var primaryStreamId: UUID?
    @Published var activeAudioStreamId: UUID?
    @Published var audioFollowsFocus: Bool = true
    @Published var isAllPaused: Bool = false

    @discardableResult
    func adoptStream(player: AVPlayer, channel: JFChannel, program: JFProgram?) -> UUID {
        let id = UUID()
        let isAlreadyPlaying = player.currentItem != nil && player.timeControlStatus == .playing
        let item = StreamItem(
            id: id,
            player: player,
            channel: channel,
            program: program,
            playSessionId: nil,
            isAdoptedFromParent: true,
            isLoading: false,
            hasRenderedVideo: isAlreadyPlaying,
            isBuffering: !isAlreadyPlaying,
            errorMessage: nil,
            loadGeneration: UUID(),
            lastObservedSeconds: player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0,
            recoveryAttempted: false
        )
        activeStreams.append(item)
        if primaryStreamId == nil {
            primaryStreamId = id
        }
        if activeAudioStreamId == nil {
            activeAudioStreamId = id
        }
        player.play()
        updateAudioRouting()
        return id
    }

    @discardableResult
    func addStream(channel: JFChannel, program: JFProgram?, appState: AppState) -> UUID? {
        guard activeStreams.count < maxStreams else { return nil }
        if let existing = activeStreams.first(where: { $0.channel.id == channel.id }) {
            return existing.id
        }

        let id = UUID()
        let generation = UUID()
        let placeholder = StreamItem(
            id: id,
            player: nil,
            channel: channel,
            program: program,
            playSessionId: nil,
            isAdoptedFromParent: false,
            isLoading: true,
            hasRenderedVideo: false,
            isBuffering: true,
            errorMessage: nil,
            loadGeneration: generation,
            lastObservedSeconds: 0,
            recoveryAttempted: false
        )
        activeStreams.append(placeholder)

        if primaryStreamId == nil {
            primaryStreamId = id
        }
        if activeAudioStreamId == nil {
            activeAudioStreamId = id
        }

        Task {
            await resolveAndAttachPlayer(
                streamId: id,
                channel: channel,
                generation: generation,
                appState: appState
            )
        }
        return id
    }

    func replaceStream(id: UUID, with newChannel: JFChannel, program: JFProgram?, appState: AppState) {
        guard let index = activeStreams.firstIndex(where: { $0.id == id }) else { return }

        // If the chosen channel is already playing in another slot, simply swap their slots
        if let otherIndex = activeStreams.firstIndex(where: { $0.channel.id == newChannel.id && $0.id != id }) {
            activeStreams.swapAt(index, otherIndex)
            if primaryStreamId == id {
                primaryStreamId = activeStreams[index].id
            }
            setAudioFocus(id: activeStreams[index].id)
            return
        }

        guard activeStreams[index].channel.id != newChannel.id || activeStreams[index].errorMessage != nil else {
            return
        }

        let oldItem = activeStreams[index]
        releaseStreamResources(oldItem, appState: appState)

        let newGeneration = UUID()
        activeStreams[index].player = nil
        activeStreams[index].channel = newChannel
        activeStreams[index].program = program
        activeStreams[index].playSessionId = nil
        activeStreams[index].isAdoptedFromParent = false
        activeStreams[index].isLoading = true
        activeStreams[index].hasRenderedVideo = false
        activeStreams[index].isBuffering = true
        activeStreams[index].errorMessage = nil
        activeStreams[index].loadGeneration = newGeneration
        activeStreams[index].lastObservedSeconds = 0
        activeStreams[index].recoveryAttempted = false

        Task {
            await resolveAndAttachPlayer(
                streamId: id,
                channel: newChannel,
                generation: newGeneration,
                appState: appState
            )
        }
    }

    func retryStream(id: UUID, appState: AppState) {
        guard let index = activeStreams.firstIndex(where: { $0.id == id }) else { return }
        let oldItem = activeStreams[index]
        releaseStreamResources(oldItem, appState: appState)

        let generation = UUID()
        let channel = oldItem.channel
        activeStreams[index].player = nil
        activeStreams[index].isLoading = true
        activeStreams[index].hasRenderedVideo = false
        activeStreams[index].isBuffering = true
        activeStreams[index].errorMessage = nil
        activeStreams[index].loadGeneration = generation
        activeStreams[index].lastObservedSeconds = 0

        Task {
            await resolveAndAttachPlayer(
                streamId: id,
                channel: channel,
                generation: generation,
                appState: appState
            )
        }
    }

    private func resolveAndAttachPlayer(
        streamId: UUID,
        channel: JFChannel,
        generation: UUID,
        appState: AppState
    ) async {
        let resolved = await JFOpenLiveStreamService.resolveStreamURLWithSession(
            appState: appState,
            channelId: channel.id,
            debug: false
        )

        guard let index = activeStreams.firstIndex(where: { $0.id == streamId }),
              activeStreams[index].loadGeneration == generation else {
            if let sid = resolved.playSessionId {
                appState.reportPlaybackStopped(itemId: channel.id, positionTicks: 0, playSessionId: sid)
            }
            return
        }

        guard let urlString = resolved.url, let url = URL(string: urlString) else {
            activeStreams[index].isLoading = false
            activeStreams[index].isBuffering = false
            activeStreams[index].errorMessage = "Unable to load live stream"
            return
        }

        let newPlayer = AVPlayer(url: url)
        newPlayer.isMuted = (activeAudioStreamId != streamId)
        if !isAllPaused {
            newPlayer.play()
        }

        activeStreams[index].player = newPlayer
        activeStreams[index].playSessionId = resolved.playSessionId
        activeStreams[index].isLoading = false
        activeStreams[index].isBuffering = true
        activeStreams[index].errorMessage = nil
        updateAudioRouting()
    }

    /// Removes the specified stream. Returns `true` if MultiView dropped to 1 stream and should exit to single-player.
    func removeStream(id: UUID, appState: AppState) -> Bool {
        guard let index = activeStreams.firstIndex(where: { $0.id == id }) else { return false }
        guard activeStreams.count > 1 else { return true }

        let removed = activeStreams.remove(at: index)
        releaseStreamResources(removed, appState: appState)

        if primaryStreamId == id {
            if let audioId = activeAudioStreamId, activeStreams.contains(where: { $0.id == audioId }) {
                primaryStreamId = audioId
            } else {
                primaryStreamId = activeStreams.first?.id
            }
        }

        if activeAudioStreamId == id {
            activeAudioStreamId = primaryStreamId ?? activeStreams.first?.id
        }
        updateAudioRouting()

        return activeStreams.count <= 1
    }

    func promoteToPrimary(id: UUID, switchLayoutIfNeeded: Bool = false) {
        guard let targetIndex = activeStreams.firstIndex(where: { $0.id == id }) else { return }

        if switchLayoutIfNeeded && layoutMode == .grid {
            layoutMode = .primarySide
        }

        if let currentPrimaryId = primaryStreamId,
           currentPrimaryId != id,
           let oldPrimaryIndex = activeStreams.firstIndex(where: { $0.id == currentPrimaryId }) {
            activeStreams.swapAt(oldPrimaryIndex, targetIndex)
        }

        primaryStreamId = id
        setAudioFocus(id: id)
    }

    func moveStream(id: UUID, offset: Int) {
        guard let index = activeStreams.firstIndex(where: { $0.id == id }) else { return }
        let newIndex = index + offset
        guard activeStreams.indices.contains(newIndex) else { return }
        activeStreams.swapAt(index, newIndex)
    }

    func setAudioFocus(id: UUID) {
        guard activeStreams.contains(where: { $0.id == id }) else { return }
        if activeAudioStreamId != id {
            activeAudioStreamId = id
        }
        updateAudioRouting()
    }

    func togglePlayPauseAll() {
        isAllPaused.toggle()
        for item in activeStreams {
            if isAllPaused {
                item.player?.pause()
            } else {
                item.player?.play()
            }
        }
    }

    func syncPrograms(_ programsMap: [String: JFProgram]) {
        for idx in activeStreams.indices {
            if let updated = programsMap[activeStreams[idx].channel.id] {
                activeStreams[idx].program = updated
            }
        }
    }

    func monitorPlaybackHealth(appState: AppState) {
        for idx in activeStreams.indices {
            let item = activeStreams[idx]
            guard let player = item.player, !item.isLoading else { continue }

            let currentSec = player.currentTime().seconds
            let validSec = currentSec.isFinite ? currentSec : 0
            let isAdvancing = validSec > 0 && abs(validSec - item.lastObservedSeconds) > 0.01
            activeStreams[idx].lastObservedSeconds = validSec

            if (isAdvancing || (player.timeControlStatus == .playing && validSec > 0.2)) && !item.hasRenderedVideo {
                activeStreams[idx].hasRenderedVideo = true
                activeStreams[idx].isBuffering = false
            } else if item.hasRenderedVideo {
                let waiting = !isAllPaused && (player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
                if activeStreams[idx].isBuffering != waiting {
                    activeStreams[idx].isBuffering = waiting
                }
            }

            let failed = player.status == .failed || player.currentItem?.status == .failed
            if failed && item.errorMessage == nil {
                if !item.recoveryAttempted {
                    activeStreams[idx].recoveryAttempted = true
                    retryStream(id: item.id, appState: appState)
                } else {
                    activeStreams[idx].errorMessage = "Playback interrupted"
                    activeStreams[idx].isBuffering = false
                }
            }
        }
    }

    func streamToKeep(preferredId: UUID?) -> StreamItem? {
        if let preferredId, let match = activeStreams.first(where: { $0.id == preferredId }) {
            return match
        }
        if let audioId = activeAudioStreamId, let match = activeStreams.first(where: { $0.id == audioId }) {
            return match
        }
        if let primId = primaryStreamId, let match = activeStreams.first(where: { $0.id == primId }) {
            return match
        }
        return activeStreams.first
    }

    func cleanup(keepingPlayer: AVPlayer?, keptStreamId: UUID?, appState: AppState) {
        for item in activeStreams {
            if item.id == keptStreamId || (keepingPlayer != nil && item.player === keepingPlayer) {
                continue
            }
            releaseStreamResources(item, appState: appState)
        }
        activeStreams.removeAll()
    }

    private func releaseStreamResources(_ item: StreamItem, appState: AppState) {
        item.player?.pause()
        item.player?.replaceCurrentItem(with: nil)
        if !item.isAdoptedFromParent {
            appState.reportPlaybackStopped(
                itemId: item.channel.id,
                positionTicks: 0,
                playSessionId: item.playSessionId
            )
        }
    }

    private func updateAudioRouting() {
        for item in activeStreams {
            item.player?.isMuted = (item.id != activeAudioStreamId)
        }
    }
}

// MARK: - Redesigned MultiView Player View

struct TVMultiViewPlayerView: View {
    let channel: JFChannel
    let program: JFProgram?
    var existingPlayer: AVPlayer? = nil
    let availableChannels: [JFChannel]
    let channelPrograms: [String: JFProgram]
    let onSelectStreamToKeep: (JFChannel, AVPlayer?) -> Void

    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var multiVM = TVMultiViewModel()

    @State private var channels: [JFChannel] = []
    @State private var programs: [String: JFProgram] = [:]

    @State private var controlsVisible = true
    @State private var showQuickSwitchDrawer = false
    @State private var drawerMode: TVMultiViewDrawerMode = .add
    @State private var drawerFilter: TVMultiViewChannelFilter = .all

    @State private var lastFocusedStreamId: UUID?
    @State private var recentlyFocusedStreamId: UUID?
    @State private var controlsAutoHideTask: Task<Void, Never>?
    @State private var drawerAutoHideTask: Task<Void, Never>?
    @State private var focusBadgeHideTask: Task<Void, Never>?
    @State private var hasAutoPromptedInitialAdd = false

    @FocusState private var focusedTarget: TVMultiViewFocusTarget?

    private var stageLayoutAnimation: Animation {
        .spring(response: 0.42, dampingFraction: 0.84)
    }

    private var resolvedActionStream: TVMultiViewModel.StreamItem? {
        multiVM.streamToKeep(preferredId: lastFocusedStreamId)
    }

    private var availableDrawerFilters: [TVMultiViewChannelFilter] {
        var filters: [TVMultiViewChannelFilter] = [.all]
        if channels.contains(where: \.isFavorite) {
            filters.append(.favorites)
        }
        if channels.contains(where: { programs[$0.id]?.isSports == true }) {
            filters.append(.sports)
        }
        if channels.contains(where: { programs[$0.id]?.isNews == true }) {
            filters.append(.news)
        }
        return filters
    }

    private var drawerFilteredChannels: [JFChannel] {
        let activeIds = Set(multiVM.activeStreams.map(\.channel.id))
        let replacingChannelId: String? = {
            if case .replace(let streamId) = drawerMode {
                return multiVM.activeStreams.first(where: { $0.id == streamId })?.channel.id
            }
            return nil
        }()

        return channels.filter { ch in
            // Exclude channels already active in other tiles, but keep the target tile's own channel
            // in Replace mode so Quick Switch scrolls naturally to its position in the lineup.
            if activeIds.contains(ch.id) && ch.id != replacingChannelId {
                return false
            }
            switch drawerFilter {
            case .all:
                return true
            case .favorites:
                return ch.isFavorite
            case .sports:
                return programs[ch.id]?.isSports == true
            case .news:
                return programs[ch.id]?.isNews == true
            }
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if multiVM.activeStreams.isEmpty {
                ProgressView()
                    .scaleEffect(2.0)
                    .tint(.white)
            } else {
                // Top 14pt spatial focus wake strip when HUD is hidden
                if !controlsVisible && !showQuickSwitchDrawer {
                    VStack {
                        Button {
                            revealControls(focusToolbar: true)
                        } label: {
                            Color.white.opacity(0.001)
                                .frame(maxWidth: .infinity)
                                .frame(height: 14)
                        }
                        .buttonStyle(TVClearButtonStyle())
                        .focused($focusedTarget, equals: .topWakeStrip)

                        Spacer()
                    }
                    .ignoresSafeArea()
                    .zIndex(5)
                }

                // MultiView Video Stage (persistent AVPlayerLayers across all layout modes)
                let currentStageTopInset: CGFloat = (controlsVisible && !showQuickSwitchDrawer) ? 114 : 40
                let currentStageBottomInset: CGFloat = 40
                TVMultiViewStageLayout(
                    mode: multiVM.layoutMode,
                    orderedIds: multiVM.activeStreams.map(\.id),
                    primaryId: multiVM.primaryStreamId,
                    topInset: currentStageTopInset,
                    bottomInset: currentStageBottomInset
                ) {
                    ForEach(Array(multiVM.activeStreams.enumerated()), id: \.element.id) { index, item in
                        let isPrimary = (item.id == (multiVM.primaryStreamId ?? multiVM.activeStreams.first?.id))
                        let isAudio = (item.id == multiVM.activeAudioStreamId)
                        let isFocusedTile = (focusedTarget == .tile(item.id))

                        TVMultiViewStreamTileView(
                            item: item,
                            index: index,
                            totalStreams: multiVM.activeStreams.count,
                            layoutMode: multiVM.layoutMode,
                            stageTopInset: currentStageTopInset,
                            isPrimary: isPrimary,
                            isActiveAudio: isAudio,
                            audioFollowsFocus: multiVM.audioFollowsFocus,
                            isAllPaused: multiVM.isAllPaused,
                            isFocusedTile: isFocusedTile,
                            showMetadataOverlay: controlsVisible || recentlyFocusedStreamId == item.id || !item.hasRenderedVideo || item.errorMessage != nil,
                            serverURL: appState.serverURL,
                            authToken: !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey,
                            focusedTarget: $focusedTarget,
                            onTileClicked: {
                                handleTileClick(item: item, isPrimary: isPrimary)
                            },
                            onPromotePrimary: {
                                withAnimation(stageLayoutAnimation) {
                                    multiVM.promoteToPrimary(id: item.id, switchLayoutIfNeeded: true)
                                }
                            },
                            onSwitchToGrid: {
                                withAnimation(stageLayoutAnimation) {
                                    multiVM.layoutMode = .grid
                                }
                            },
                            onSwapChannel: {
                                openQuickSwitchDrawer(mode: .replace(item.id))
                            },
                            onAddChannel: {
                                openQuickSwitchDrawer(mode: .add)
                            },
                            onToggleAudioLock: {
                                multiVM.setAudioFocus(id: item.id)
                                multiVM.audioFollowsFocus.toggle()
                            },
                            onMoveEarlier: {
                                withAnimation(stageLayoutAnimation) {
                                    multiVM.moveStream(id: item.id, offset: -1)
                                }
                            },
                            onMoveLater: {
                                withAnimation(stageLayoutAnimation) {
                                    multiVM.moveStream(id: item.id, offset: 1)
                                }
                            },
                            onWatchFullScreen: {
                                dismissMultiView(keepingStreamId: item.id)
                            },
                            onRetry: {
                                multiVM.retryStream(id: item.id, appState: appState)
                            },
                            onRemove: {
                                removeStreamWithAnimation(id: item.id)
                            }
                        )
                        .layoutValue(key: TVMultiViewStreamIDKey.self, value: item.id)
                        .zIndex(tileZIndex(isFocused: isFocusedTile, isPrimary: isPrimary))
                    }
                }
                .ignoresSafeArea()
                .disabled(showQuickSwitchDrawer)
                .zIndex(10)

                // Bottom 14pt spatial focus wake strip to pull up Quick Switch with Down on remote
                if !showQuickSwitchDrawer {
                    VStack {
                        Spacer()

                        Button {
                            if multiVM.activeStreams.count <= 1 {
                                openQuickSwitchDrawer(mode: .add)
                            } else if let targetId = lastFocusedStreamId ?? multiVM.primaryStreamId {
                                openQuickSwitchDrawer(mode: .replace(targetId))
                            } else {
                                openQuickSwitchDrawer(mode: .add)
                            }
                        } label: {
                            Color.white.opacity(0.001)
                                .frame(maxWidth: .infinity)
                                .frame(height: 14)
                        }
                        .buttonStyle(TVClearButtonStyle())
                        .focused($focusedTarget, equals: .bottomWakeStrip)
                    }
                    .ignoresSafeArea()
                    .zIndex(15)
                }

                // Floating Top Liquid Glass Control Bar
                if controlsVisible && !showQuickSwitchDrawer {
                    topLiquidGlassControlBar
                        .zIndex(25)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                // Quick Switch Styled Add / Swap Channel Drawer
                if showQuickSwitchDrawer {
                    multiViewQuickSwitchDrawer
                        .zIndex(40)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onPlayPauseCommand {
            multiVM.togglePlayPauseAll()
            if !showQuickSwitchDrawer {
                revealControls(focusToolbar: false)
            }
        }
        .onExitCommand {
            handleBackCommand()
        }
        .onChange(of: focusedTarget) { _, newTarget in
            handleFocusChange(newTarget)
        }
        .task(id: channel.id) {
            if channels.isEmpty {
                channels = availableChannels
            }
            if programs.isEmpty {
                programs = channelPrograms
            }

            if multiVM.activeStreams.isEmpty {
                let firstId: UUID?
                if let existingPlayer = existingPlayer, existingPlayer.currentItem != nil {
                    firstId = multiVM.adoptStream(
                        player: existingPlayer,
                        channel: channel,
                        program: program ?? programs[channel.id]
                    )
                } else {
                    firstId = multiVM.addStream(
                        channel: channel,
                        program: program ?? programs[channel.id],
                        appState: appState
                    )
                }

                if let firstId {
                    lastFocusedStreamId = firstId
                    focusedTarget = .tile(firstId)
                }
            }

            await refreshChannelsAndProgramsIfNeeded(forcePrograms: false)

            // Automatically present the Quick Switch Add Channel drawer when entering MultiView with 1 stream
            if !hasAutoPromptedInitialAdd && multiVM.activeStreams.count == 1 {
                hasAutoPromptedInitialAdd = true
                try? await Task.sleep(nanoseconds: 180_000_000)
                if !Task.isCancelled && multiVM.activeStreams.count == 1 {
                    openQuickSwitchDrawer(mode: .add)
                }
            }
        }
        .task {
            // Lightweight playback health & program refresh loop using Swift Concurrency
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { break }
                multiVM.monitorPlaybackHealth(appState: appState)
                ticks += 1
                if ticks >= 60 {
                    ticks = 0
                    await refreshChannelsAndProgramsIfNeeded(forcePrograms: true)
                }
            }
        }
        .onDisappear {
            controlsAutoHideTask?.cancel()
            drawerAutoHideTask?.cancel()
            focusBadgeHideTask?.cancel()
        }
    }

    // MARK: - Top Control Bar

    private func filterPillRole(for filter: TVMultiViewChannelFilter, isSelected: Bool) -> TVPlayerPillRole {
        guard isSelected else { return .neutral }
        switch filter {
        case .all:
            return .selectedBlue
        case .favorites:
            return .amber
        case .sports:
            return .emerald
        case .news:
            return .indigo
        }
    }

    private var topLiquidGlassControlBar: some View {
        VStack(spacing: 0) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 12) {
                    // Layout Presets
                    HStack(spacing: 8) {
                        ForEach(TVMultiViewLayoutMode.allCases) { mode in
                            let isSelected = (multiVM.layoutMode == mode)
                            Button {
                                withAnimation(stageLayoutAnimation) {
                                    if mode.usesPrimaryStage && multiVM.primaryStreamId == nil {
                                        multiVM.primaryStreamId = lastFocusedStreamId ?? multiVM.activeStreams.first?.id
                                    }
                                    multiVM.layoutMode = mode
                                }
                                resetControlsAutoHideTimer()
                            } label: {
                                Label(mode.title, systemImage: mode.icon)
                            }
                            .buttonStyle(TVMultiViewToolbarButtonStyle(role: isSelected ? .selectedBlue : .neutral))
                            .focused($focusedTarget, equals: .layout(mode))
                        }
                    }

                    Spacer(minLength: 12)

                    // Stream Management & Audio Controls
                    HStack(spacing: 8) {
                        if multiVM.activeStreams.count < multiVM.maxStreams {
                            Button {
                                openQuickSwitchDrawer(mode: .add)
                            } label: {
                                Label("Add (\(multiVM.activeStreams.count)/\(multiVM.maxStreams))", systemImage: "plus")
                            }
                            .buttonStyle(TVMultiViewToolbarButtonStyle(role: .emerald))
                            .focused($focusedTarget, equals: .addChannel)
                        }

                        if let target = resolvedActionStream {
                            Button {
                                openQuickSwitchDrawer(mode: .replace(target.id))
                            } label: {
                                Label("Swap", systemImage: "rectangle.stack.badge.play")
                            }
                            .buttonStyle(TVMultiViewToolbarButtonStyle(role: .neutral))
                            .focused($focusedTarget, equals: .swapChannel)
                        }

                        Button {
                            multiVM.audioFollowsFocus.toggle()
                            if multiVM.audioFollowsFocus, let focusedStreamId = lastFocusedStreamId {
                                multiVM.setAudioFocus(id: focusedStreamId)
                            }
                            resetControlsAutoHideTimer()
                        } label: {
                            Label(
                                multiVM.audioFollowsFocus ? "Follow Audio" : "Audio Locked",
                                systemImage: multiVM.audioFollowsFocus ? "speaker.wave.2.fill" : "lock.fill"
                            )
                        }
                        .buttonStyle(TVMultiViewToolbarButtonStyle(role: multiVM.audioFollowsFocus ? .neutral : .amber))
                        .focused($focusedTarget, equals: .audioMode)

                        if multiVM.activeStreams.count > 1, let target = resolvedActionStream {
                            Button {
                                removeStreamWithAnimation(id: target.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(TVMultiViewToolbarButtonStyle(role: .destructive, isCompactIconOnly: true))
                            .focused($focusedTarget, equals: .removeStream)
                        }

                        Button {
                            dismissMultiView(keepingStreamId: resolvedActionStream?.id)
                        } label: {
                            Label("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                        .buttonStyle(TVMultiViewToolbarButtonStyle(role: .neutral))
                        .focused($focusedTarget, equals: .exitFullScreen)
                    }
                }
            }
            .padding(.horizontal, 52)
            .padding(.top, 26)
            .padding(.bottom, 16)
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0.84), Color.black.opacity(0.45), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            )

            Spacer()
        }
        .ignoresSafeArea()
    }

    // MARK: - Quick Switch Styled Add & Replace Channel Drawer

    private var multiViewQuickSwitchDrawer: some View {
        let isAddMode = (drawerMode == .add)
        let replaceTargetStream: TVMultiViewModel.StreamItem? = {
            if case .replace(let streamId) = drawerMode {
                return multiVM.activeStreams.first(where: { $0.id == streamId })
            }
            return nil
        }()
        let canToggleAddAndSwap = (multiVM.activeStreams.count >= 1)
            && (isAddMode ? (resolvedActionStream != nil) : (multiVM.activeStreams.count < multiVM.maxStreams))
        let displayedChannels = drawerFilteredChannels
        let headerAccent = isAddMode ? TVQuickSwitchPalette.emeraldBright : TVQuickSwitchPalette.electricBlueBright

        return VStack(spacing: 0) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Spacer()
                    Capsule()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 52, height: 6)
                        .glassEffect(.clear, in: .capsule)
                    Spacer()
                }
                .padding(.top, 12)

                // Row 1: Header Title Badge & Dedicated Close Button
                GlassEffectContainer(spacing: 16) {
                    HStack(alignment: .center, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: isAddMode ? "plus.rectangle.on.rectangle" : "rectangle.stack.badge.play")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(headerAccent)

                            Text(
                                isAddMode
                                    ? "Add to MultiView • \(multiVM.activeStreams.count)/\(multiVM.maxStreams)"
                                    : "Quick Switch • \(replaceTargetStream?.channel.name ?? "Stream")"
                            )
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .glassEffect(.clear, in: .capsule)
                        .layoutPriority(1)

                        Spacer(minLength: 16)

                        Button {
                            closeQuickSwitchDrawer()
                        } label: {
                            Label("Close", systemImage: "xmark")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .focused($focusedTarget, equals: .drawerClose)
                    }
                    .frame(maxWidth: .infinity)
                    .focusSection()
                }
                .padding(.horizontal, 36)

                // Row 2: Smart Category Filter Bar & Mode Toggle
                if availableDrawerFilters.count > 1 || canToggleAddAndSwap {
                    GlassEffectContainer(spacing: 8) {
                        HStack(alignment: .center, spacing: 10) {
                            if availableDrawerFilters.count > 1 {
                                ForEach(availableDrawerFilters) { filter in
                                    let isSelected = (drawerFilter == filter)
                                    Button {
                                        drawerFilter = filter
                                        resetDrawerAutoHideTimer()
                                    } label: {
                                        Label(filter.rawValue, systemImage: filter.icon)
                                    }
                                    .buttonStyle(TVPlayerPillButtonStyle(role: filterPillRole(for: filter, isSelected: isSelected)))
                                    .focused($focusedTarget, equals: .drawerFilter(filter))
                                }
                            }

                            Spacer()

                            Text("\(displayedChannels.count) \(displayedChannels.count == 1 ? "Channel" : "Channels")")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.75))

                            if canToggleAddAndSwap {
                                Button {
                                    if isAddMode, let target = resolvedActionStream {
                                        drawerMode = .replace(target.id)
                                    } else if multiVM.activeStreams.count < multiVM.maxStreams {
                                        drawerMode = .add
                                    }
                                    resetDrawerAutoHideTimer()
                                } label: {
                                    Label(
                                        isAddMode
                                            ? "Swap \(resolvedActionStream?.channel.name ?? "Current")"
                                            : "Add New Stream",
                                        systemImage: isAddMode ? "arrow.triangle.2.circlepath" : "plus"
                                    )
                                }
                                .buttonStyle(TVPlayerPillButtonStyle(role: isAddMode ? .neutral : .emerald))
                                .focused($focusedTarget, equals: .drawerModeToggle)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .focusSection()
                    }
                    .padding(.horizontal, 36)
                }

                if displayedChannels.isEmpty {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            Image(systemName: "tv.and.mediabox")
                                .font(.title2)
                                .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
                            Text(channels.isEmpty ? "Loading channels…" : "No matching channels available")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        Spacer()
                    }
                    .frame(height: 188)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 24) {
                                ForEach(displayedChannels) { ch in
                                    let isCurrentTarget = (replaceTargetStream?.channel.id == ch.id)
                                    let prog = programs[ch.id]
                                    let targetImageId = prog?.id ?? ch.id
                                    let isRecording = (prog?.timerId != nil || prog?.seriesTimerId != nil)
                                    let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
                                    let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey
                                    let imageURL = URL(string: "\(server)/Items/\(targetImageId)/Images/Primary?api_key=\(token)&maxWidth=600&quality=80")

                                    Button {
                                        applyDrawerChannelSelection(ch)
                                    } label: {
                                        ZStack {
                                            CachedAsyncImage(url: imageURL) { phase in
                                                switch phase {
                                                case .success(let img):
                                                    img
                                                        .resizable()
                                                        .aspectRatio(contentMode: .fill)
                                                default:
                                                    TVQuickSwitchPalette.slateFill
                                                }
                                            }
                                            .frame(width: 260, height: 146)
                                            .clipped()

                                            LinearGradient(
                                                colors: [.clear, Color.black.opacity(0.55), Color.black.opacity(0.94)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )

                                            // Top-Right Action Pill (Current / Add / Switch)
                                            VStack {
                                                HStack {
                                                    if ch.isFavorite {
                                                        Image(systemName: "star.fill")
                                                            .font(.system(size: 11, weight: .bold))
                                                            .foregroundStyle(TVQuickSwitchPalette.favoriteStarYellow)
                                                            .padding(6)
                                                            .background(Circle().fill(TVQuickSwitchPalette.slateElevatedFill))
                                                            .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                                                    }
                                                    Spacer()
                                                    HStack(spacing: 4) {
                                                        Image(systemName: isCurrentTarget ? "checkmark.circle.fill" : (isAddMode ? "plus" : "arrow.left.arrow.right"))
                                                            .font(.system(size: 10, weight: .bold))
                                                        Text(isCurrentTarget ? "CURRENT" : (isAddMode ? "ADD" : "SWITCH"))
                                                            .font(.system(size: 10, weight: .heavy))
                                                    }
                                                    .foregroundStyle(.white)
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 4)
                                                    .background {
                                                        if isCurrentTarget {
                                                            Capsule().fill(
                                                                LinearGradient(
                                                                    colors: TVQuickSwitchPalette.electricBlueGradient,
                                                                    startPoint: .topLeading,
                                                                    endPoint: .bottomTrailing
                                                                )
                                                            )
                                                        } else if isAddMode {
                                                            Capsule().fill(
                                                                LinearGradient(
                                                                    colors: TVQuickSwitchPalette.emeraldGradient,
                                                                    startPoint: .topLeading,
                                                                    endPoint: .bottomTrailing
                                                                )
                                                            )
                                                        } else {
                                                            Capsule().fill(TVQuickSwitchPalette.slateElevatedFill)
                                                        }
                                                    }
                                                    .overlay(
                                                        Capsule().strokeBorder(
                                                            Color.white.opacity(isCurrentTarget || isAddMode ? 0.45 : 0.30),
                                                            lineWidth: 1
                                                        )
                                                    )
                                                }
                                                .padding(8)
                                                Spacer()
                                            }

                                            // Bottom Channel Logo + Airing Program Metadata
                                            VStack {
                                                Spacer()
                                                HStack(spacing: 8) {
                                                    ChannelImageView(
                                                        baseUrl: appState.serverURL,
                                                        apiKey: token,
                                                        channelId: ch.id
                                                    )
                                                    .frame(width: 34, height: 34)
                                                    .shadow(color: .black.opacity(0.9), radius: 3)

                                                    VStack(alignment: .leading, spacing: 2) {
                                                        if let progName = prog?.name, !progName.isEmpty {
                                                            Text(progName)
                                                                .font(.system(size: 13, weight: .bold))
                                                                .foregroundStyle(.white)
                                                                .lineLimit(1)
                                                                .truncationMode(.tail)
                                                        }

                                                        HStack(spacing: 4) {
                                                            if let number = ch.number, !number.isEmpty {
                                                                Text(number)
                                                                    .font(.system(size: 11, weight: .bold))
                                                                    .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
                                                            }
                                                            Text(ch.name)
                                                                .font(.system(size: 11, weight: .semibold))
                                                                .foregroundStyle(.white.opacity(0.9))
                                                                .lineLimit(1)
                                                                .truncationMode(.tail)
                                                        }
                                                    }
                                                    .frame(maxWidth: 165, alignment: .leading)

                                                    Spacer()

                                                    if isRecording {
                                                        Image(systemName: "record.circle")
                                                            .font(.system(size: 15))
                                                            .foregroundStyle(.red)
                                                            .shadow(color: .black.opacity(0.8), radius: 3)
                                                    }
                                                }
                                                .padding(8)
                                            }
                                        }
                                        .frame(width: 260, height: 146)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                    .buttonStyle(TVQuickSwitchButtonStyle(isCurrent: isCurrentTarget))
                                    .focused($focusedTarget, equals: .drawerCard(ch.id))
                                    .id(ch.id)
                                }
                            }
                            .padding(.horizontal, 36)
                            .padding(.vertical, 14)
                        }
                        .frame(height: 188)
                        .contentMargins(.vertical, 0, for: .scrollContent)
                        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                        .focusSection()
                        .onAppear {
                            scrollAndFocusDrawerInitialChannel(in: displayedChannels, proxy: proxy)
                        }
                        .onChange(of: drawerFilter) { _, _ in
                            if let firstId = drawerFilteredChannels.first?.id {
                                proxy.scrollTo(firstId, anchor: .leading)
                            }
                        }
                        .onChange(of: channels.count) { _, _ in
                            guard showQuickSwitchDrawer else { return }
                            if case .drawerCard = focusedTarget { return }
                            scrollAndFocusDrawerInitialChannel(in: drawerFilteredChannels, proxy: proxy)
                        }
                    }
                }
            }
            .padding(.bottom, 18)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color.black.opacity(0.24))

                    Color.clear
                        .glassEffect(.regular, in: .rect(cornerRadius: 28))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 14)
            .padding(.horizontal, 48)
            .padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
        .focusSection()
    }

    // MARK: - Interaction & Navigation Helpers

    private func tileZIndex(isFocused: Bool, isPrimary: Bool) -> Double {
        if multiVM.layoutMode == .pipOverlay {
            if isPrimary {
                return 1
            }
            return isFocused ? 30 : 20
        }
        if isFocused {
            return 30
        }
        return isPrimary ? 15 : 10
    }

    private func handleTileClick(item: TVMultiViewModel.StreamItem, isPrimary: Bool) {
        if item.errorMessage != nil {
            multiVM.retryStream(id: item.id, appState: appState)
            return
        }

        // In Primary layouts (Side Rail, Cinema Dock, PiP Stack):
        // Clicking any secondary stream immediately swaps/promotes it into the Primary hero stage!
        if multiVM.layoutMode.usesPrimaryStage {
            if !isPrimary {
                withAnimation(stageLayoutAnimation) {
                    multiVM.promoteToPrimary(id: item.id, switchLayoutIfNeeded: false)
                }
                pulseFocusedBadge(for: item.id)
                if controlsVisible {
                    resetControlsAutoHideTimer()
                }
            } else {
                // Clicking the Primary stream toggles the Top Liquid Glass HUD cleanly
                if controlsVisible {
                    hideControls()
                } else {
                    revealControls(focusToolbar: false)
                }
            }
            return
        }

        // In Equal Grid layout:
        // First click reveals the HUD controls (or switches audio if locked).
        // Clicking while controls are already visible zooms that stream into Side Rail Primary mode!
        if !multiVM.audioFollowsFocus && multiVM.activeAudioStreamId != item.id {
            multiVM.setAudioFocus(id: item.id)
            pulseFocusedBadge(for: item.id)
            if controlsVisible {
                resetControlsAutoHideTimer()
            }
            return
        }

        if !controlsVisible {
            revealControls(focusToolbar: false)
        } else if multiVM.activeStreams.count > 1 {
            withAnimation(stageLayoutAnimation) {
                multiVM.promoteToPrimary(id: item.id, switchLayoutIfNeeded: true)
            }
            resetControlsAutoHideTimer()
        } else {
            openQuickSwitchDrawer(mode: .add)
        }
    }

    private func handleFocusChange(_ newTarget: TVMultiViewFocusTarget?) {
        guard let newTarget else { return }

        switch newTarget {
        case .topWakeStrip:
            revealControls(focusToolbar: true)

        case .bottomWakeStrip:
            if multiVM.activeStreams.count <= 1 {
                openQuickSwitchDrawer(mode: .add)
            } else if let targetId = lastFocusedStreamId ?? multiVM.primaryStreamId {
                openQuickSwitchDrawer(mode: .replace(targetId))
            } else {
                openQuickSwitchDrawer(mode: .add)
            }

        case .tile(let streamId):
            lastFocusedStreamId = streamId
            pulseFocusedBadge(for: streamId)
            if multiVM.audioFollowsFocus {
                multiVM.setAudioFocus(id: streamId)
            }
            if controlsVisible {
                resetControlsAutoHideTimer()
            }

        case .layout, .addChannel, .swapChannel, .audioMode, .removeStream, .exitFullScreen:
            resetControlsAutoHideTimer()

        case .drawerModeToggle, .drawerFilter, .drawerClose, .drawerCard:
            if showQuickSwitchDrawer {
                resetDrawerAutoHideTimer()
            }
        }
    }

    private func pulseFocusedBadge(for streamId: UUID) {
        focusBadgeHideTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            recentlyFocusedStreamId = streamId
        }
        focusBadgeHideTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) {
                if recentlyFocusedStreamId == streamId {
                    recentlyFocusedStreamId = nil
                }
            }
        }
    }

    private func revealControls(focusToolbar: Bool) {
        withAnimation(stageLayoutAnimation) {
            controlsVisible = true
        }
        if focusToolbar {
            focusedTarget = .layout(multiVM.layoutMode)
        }
        resetControlsAutoHideTimer()
    }

    private func hideControls() {
        controlsAutoHideTask?.cancel()
        withAnimation(stageLayoutAnimation) {
            controlsVisible = false
        }
        if let targetId = lastFocusedStreamId ?? multiVM.primaryStreamId ?? multiVM.activeStreams.first?.id {
            focusedTarget = .tile(targetId)
        }
    }

    private func resetControlsAutoHideTimer() {
        controlsAutoHideTask?.cancel()
        guard !showQuickSwitchDrawer else { return }
        controlsAutoHideTask = Task {
            try? await Task.sleep(nanoseconds: 7_500_000_000)
            guard !Task.isCancelled else { return }
            guard !showQuickSwitchDrawer else { return }
            let wasOnToolbar: Bool = {
                switch focusedTarget {
                case .layout, .addChannel, .swapChannel, .audioMode, .removeStream, .exitFullScreen:
                    return true
                default:
                    return false
                }
            }()
            withAnimation(stageLayoutAnimation) {
                controlsVisible = false
            }
            if wasOnToolbar, let restoreId = lastFocusedStreamId ?? multiVM.primaryStreamId ?? multiVM.activeStreams.first?.id {
                focusedTarget = .tile(restoreId)
            }
        }
    }

    private func openQuickSwitchDrawer(mode: TVMultiViewDrawerMode) {
        controlsAutoHideTask?.cancel()
        drawerMode = mode
        drawerFilter = .all
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            controlsVisible = false
            showQuickSwitchDrawer = true
        }
        resetDrawerAutoHideTimer()
    }

    private func closeQuickSwitchDrawer(focusStreamId: UUID? = nil) {
        drawerAutoHideTask?.cancel()
        drawerAutoHideTask = nil
        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            showQuickSwitchDrawer = false
        }
        if let restoreId = focusStreamId ?? lastFocusedStreamId ?? multiVM.primaryStreamId ?? multiVM.activeStreams.first?.id {
            focusedTarget = .tile(restoreId)
        }
    }

    private func resetDrawerAutoHideTimer() {
        drawerAutoHideTask?.cancel()
        guard showQuickSwitchDrawer else { return }
        drawerAutoHideTask = Task {
            try? await Task.sleep(nanoseconds: 16_000_000_000)
            guard !Task.isCancelled, showQuickSwitchDrawer else { return }
            closeQuickSwitchDrawer()
        }
    }

    private func scrollAndFocusDrawerInitialChannel(in displayedChannels: [JFChannel], proxy: ScrollViewProxy) {
        guard !displayedChannels.isEmpty else {
            focusedTarget = .drawerClose
            return
        }

        let preferredChannelId: String = {
            if case .replace(let streamId) = drawerMode,
               let cid = multiVM.activeStreams.first(where: { $0.id == streamId })?.channel.id,
               displayedChannels.contains(where: { $0.id == cid }) {
                return cid
            }

            // In Add mode, anchor right next to the user's currently focused channel in the lineup
            let referenceChannelId = resolvedActionStream?.channel.id ?? channel.id
            if let fullIdx = channels.firstIndex(where: { $0.id == referenceChannelId }) {
                for offset in 1..<channels.count {
                    let candidate = channels[(fullIdx + offset) % channels.count]
                    if displayedChannels.contains(where: { $0.id == candidate.id }) {
                        return candidate.id
                    }
                }
            }
            return displayedChannels[0].id
        }()

        focusedTarget = .drawerCard(preferredChannelId)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            proxy.scrollTo(preferredChannelId, anchor: .center)
            if showQuickSwitchDrawer {
                if case .drawerCard = focusedTarget {
                    // Focus already placed on card
                } else {
                    focusedTarget = .drawerCard(preferredChannelId)
                }
            }
        }
    }

    private func applyDrawerChannelSelection(_ selectedChannel: JFChannel) {
        let prog = programs[selectedChannel.id]
        switch drawerMode {
        case .add:
            var addedId: UUID?
            withAnimation(stageLayoutAnimation) {
                addedId = multiVM.addStream(channel: selectedChannel, program: prog, appState: appState)
            }
            if let addedId {
                lastFocusedStreamId = addedId
                pulseFocusedBadge(for: addedId)
            }
            closeQuickSwitchDrawer(focusStreamId: addedId)

        case .replace(let streamId):
            let currentId = multiVM.activeStreams.first(where: { $0.id == streamId })?.channel.id
            if currentId != selectedChannel.id {
                withAnimation(stageLayoutAnimation) {
                    multiVM.replaceStream(id: streamId, with: selectedChannel, program: prog, appState: appState)
                }
            }
            lastFocusedStreamId = streamId
            pulseFocusedBadge(for: streamId)
            closeQuickSwitchDrawer(focusStreamId: streamId)
        }
    }

    private func removeStreamWithAnimation(id: UUID) {
        var shouldExit = false
        withAnimation(stageLayoutAnimation) {
            shouldExit = multiVM.removeStream(id: id, appState: appState)
        }
        if shouldExit {
            dismissMultiView(keepingStreamId: multiVM.activeStreams.first?.id)
        } else {
            let nextFocusId = multiVM.primaryStreamId ?? multiVM.activeStreams.first?.id
            lastFocusedStreamId = nextFocusId
            if let nextFocusId {
                focusedTarget = .tile(nextFocusId)
            }
            if controlsVisible {
                resetControlsAutoHideTimer()
            }
        }
    }

    private func handleBackCommand() {
        if showQuickSwitchDrawer {
            closeQuickSwitchDrawer()
            return
        }
        dismissMultiView(keepingStreamId: nil)
    }

    private func dismissMultiView(keepingStreamId: UUID?) {
        controlsAutoHideTask?.cancel()
        drawerAutoHideTask?.cancel()
        focusBadgeHideTask?.cancel()

        let chosen = multiVM.streamToKeep(preferredId: keepingStreamId)
        let keptPlayer = chosen?.player
        if let chosen {
            keptPlayer?.isMuted = false
            if multiVM.isAllPaused {
                keptPlayer?.play()
            }
            onSelectStreamToKeep(chosen.channel, keptPlayer)
        }
        multiVM.cleanup(keepingPlayer: keptPlayer, keptStreamId: chosen?.id, appState: appState)
        dismiss()
    }

    // MARK: - Live Channels & EPG Fetching

    private func refreshChannelsAndProgramsIfNeeded(forcePrograms: Bool) async {
        guard !appState.serverURL.isEmpty else { return }
        let server = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        let token = !appState.accessToken.isEmpty ? appState.accessToken : appState.apiKey

        if channels.isEmpty {
            var comps = URLComponents(string: "\(server)/LiveTv/Channels")
            var items: [URLQueryItem] = [
                URLQueryItem(name: "Limit", value: "500"),
                URLQueryItem(name: "StartIndex", value: "0"),
                URLQueryItem(name: "EnableImages", value: "true"),
                URLQueryItem(name: "EnableUserData", value: "true")
            ]
            if !appState.userID.isEmpty {
                items.append(URLQueryItem(name: "UserId", value: appState.userID))
            }
            comps?.queryItems = items

            if let url = comps?.url {
                var req = URLRequest(url: url)
                if !token.isEmpty {
                    req.setValue(token, forHTTPHeaderField: "X-Emby-Token")
                    req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization")
                }
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let rawItems = (obj["Items"] ?? obj["items"]) as? [[String: Any]] {
                    let parsed = rawItems.compactMap { JFChannel(json: $0) }.sorted()
                    if !parsed.isEmpty {
                        self.channels = parsed
                    }
                }
            }
        }

        if programs.isEmpty || forcePrograms {
            var comps = URLComponents(string: "\(server)/LiveTv/Programs")
            var items: [URLQueryItem] = [
                URLQueryItem(name: "IsAiring", value: "true"),
                URLQueryItem(name: "Limit", value: "500"),
                URLQueryItem(name: "fields", value: "Overview,OfficialRating,Genres,SeriesName,EpisodeTitle,RunTimeTicks,ParentIndexNumber,IndexNumber,ChannelId,ProgramId,TimerId,SeriesTimerId,PrimaryImageAspectRatio")
            ]
            if !appState.userID.isEmpty {
                items.append(URLQueryItem(name: "userId", value: appState.userID))
            }
            comps?.queryItems = items

            if let url = comps?.url {
                var req = URLRequest(url: url)
                if !token.isEmpty {
                    req.setValue(token, forHTTPHeaderField: "X-Emby-Token")
                    req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization")
                }
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let rawItems = (obj["Items"] ?? obj["items"]) as? [[String: Any]] {
                    var progMap: [String: JFProgram] = [:]
                    for dict in rawItems {
                        if let p = JFProgram(json: dict), let cid = p.channelId {
                            progMap[cid] = p
                        }
                    }
                    self.programs = progMap
                    multiVM.syncPrograms(progMap)
                }
            }
        }
    }
}

// MARK: - Compact Top Toolbar Pill Style & MultiView Stream Tile View

private struct TVMultiViewToolbarButtonStyle: ButtonStyle {
    var role: TVPlayerPillRole = .neutral
    var isCompactIconOnly: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        TVMultiViewToolbarButtonBody(
            configuration: configuration,
            role: role,
            isCompactIconOnly: isCompactIconOnly
        )
    }

    private struct TVMultiViewToolbarButtonBody: View {
        let configuration: Configuration
        let role: TVPlayerPillRole
        let isCompactIconOnly: Bool
        @Environment(\.isFocused) private var isFocused

        private var pillGlass: Glass {
            if isFocused {
                return .regular.tint(.white).interactive()
            }
            switch role {
            case .neutral:
                return .regular.tint(Color.black.opacity(0.22)).interactive()
            case .selectedBlue:
                return .regular.tint(TVQuickSwitchPalette.electricBlueGradient[0].opacity(0.65)).interactive()
            case .emerald:
                return .regular.tint(TVQuickSwitchPalette.emeraldGradient[0].opacity(0.65)).interactive()
            case .amber:
                return .regular.tint(TVQuickSwitchPalette.amberGradient[0].opacity(0.68)).interactive()
            case .indigo:
                return .regular.tint(TVQuickSwitchPalette.indigoGradient[0].opacity(0.65)).interactive()
            case .destructive:
                return .regular.tint(TVQuickSwitchPalette.crimsonGradient[0].opacity(0.68)).interactive()
            }
        }

        private var borderStroke: Color {
            if isFocused {
                return .white
            }
            return role == .neutral ? Color.white.opacity(0.26) : Color.white.opacity(0.44)
        }

        var body: some View {
            configuration.label
                .font(.system(size: 20, weight: isFocused || role != .neutral ? .bold : .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isFocused ? TVQuickSwitchPalette.focusedInk : Color.white)
                .padding(.horizontal, isCompactIconOnly ? 13 : 15)
                .padding(.vertical, 9)
                .background {
                    if isFocused {
                        Capsule()
                            .fill(Color.white.opacity(0.94))
                    }
                }
                .glassEffect(pillGlass, in: .capsule)
                .overlay(
                    Capsule()
                        .strokeBorder(borderStroke, lineWidth: isFocused ? 2 : 1)
                )
                .scaleEffect(isFocused ? 1.04 : (configuration.isPressed ? 0.96 : 1.0))
                .shadow(
                    color: isFocused ? Color.white.opacity(0.36) : Color.black.opacity(0.38),
                    radius: isFocused ? 12 : 5,
                    x: 0,
                    y: isFocused ? 4 : 2
                )
                .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isFocused)
        }
    }
}

private struct TVMultiViewStreamTileView: View {
    let item: TVMultiViewModel.StreamItem
    let index: Int
    let totalStreams: Int
    let layoutMode: TVMultiViewLayoutMode
    let stageTopInset: CGFloat
    let isPrimary: Bool
    let isActiveAudio: Bool
    let audioFollowsFocus: Bool
    let isAllPaused: Bool
    let isFocusedTile: Bool
    let showMetadataOverlay: Bool
    let serverURL: String
    let authToken: String
    var focusedTarget: FocusState<TVMultiViewFocusTarget?>.Binding

    let onTileClicked: () -> Void
    let onPromotePrimary: () -> Void
    let onSwitchToGrid: () -> Void
    let onSwapChannel: () -> Void
    let onAddChannel: () -> Void
    let onToggleAudioLock: () -> Void
    let onMoveEarlier: () -> Void
    let onMoveLater: () -> Void
    let onWatchFullScreen: () -> Void
    let onRetry: () -> Void
    let onRemove: () -> Void

    private var isPiPFullScreenPrimary: Bool {
        layoutMode == .pipOverlay && isPrimary && totalStreams > 1
    }

    private var pipTrailingClearance: CGFloat {
        isPiPFullScreenPrimary ? 412 : 0
    }

    private var cornerRadius: CGFloat {
        if isPiPFullScreenPrimary {
            return 0
        }
        return totalStreams == 1 ? 14 : 16
    }

    var body: some View {
        GeometryReader { geo in
            let tileWidth = max(geo.size.width, 1)
            let tileHeight = max(geo.size.height, 1)

            ZStack(alignment: .leading) {
                // Visual Video & Metadata Layer strictly bounded to the layout's proposed frame
                tileVisualLayer(tileWidth: tileWidth, tileHeight: tileHeight)
                    .frame(width: tileWidth, height: tileHeight)
                    .allowsHitTesting(false)

                // Focusable Interactive Button Layer (trimmed trailing in PiP full-screen mode so Right D-pad reaches floating PiP stack)
                Button(action: onTileClicked) {
                    Color.white.opacity(0.001)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(TVClearButtonStyle())
                .frame(width: max(tileWidth - pipTrailingClearance, 1), height: tileHeight)
                .focused(focusedTarget, equals: .tile(item.id))
                .contextMenu {
                    tileContextMenuItems
                }
            }
            .frame(width: tileWidth, height: tileHeight)
        }
        .scaleEffect(scaleAmount)
        .shadow(
            color: shadowColor,
            radius: isFocusedTile ? 14 : (layoutMode == .pipOverlay && !isPrimary ? 12 : 6),
            x: 0,
            y: isFocusedTile ? 6 : 3
        )
        .animation(.spring(response: 0.26, dampingFraction: 0.82), value: isFocusedTile)
    }

    private var scaleAmount: CGFloat {
        if isPiPFullScreenPrimary {
            return 1.0
        }
        return isFocusedTile ? 1.012 : 1.0
    }

    private var activeAudioHighlightColor: Color {
        audioFollowsFocus ? TVQuickSwitchPalette.electricBlueBright : TVQuickSwitchPalette.amberBright
    }

    private var activeAudioBadgeGradient: [Color] {
        audioFollowsFocus ? TVQuickSwitchPalette.electricBlueGradient : TVQuickSwitchPalette.amberGradient
    }

    private var shadowColor: Color {
        if isPiPFullScreenPrimary {
            return .clear
        }
        if isFocusedTile {
            return Color.white.opacity(0.36)
        }
        if isActiveAudio {
            return activeAudioHighlightColor.opacity(0.32)
        }
        return Color.black.opacity(0.52)
    }

    private var borderStrokeColor: Color {
        if isPiPFullScreenPrimary {
            return .clear
        }
        if isFocusedTile {
            return .white
        }
        if isActiveAudio {
            return activeAudioHighlightColor
        }
        if layoutMode == .pipOverlay && !isPrimary {
            return Color.white.opacity(0.38)
        }
        return Color.white.opacity(0.24)
    }

    private var borderLineWidth: CGFloat {
        if isPiPFullScreenPrimary {
            return 0
        }
        if isFocusedTile {
            return 4
        }
        if isActiveAudio {
            return 3
        }
        return 1.5
    }

    @ViewBuilder
    private func tileVisualLayer(tileWidth: CGFloat, tileHeight: CGFloat) -> some View {
        let isMiniTile = tileWidth < 340
        let isCompactTile = tileWidth < 480
        let isHeroTile = tileWidth >= 760

        let hudLeadingPad: CGFloat = isPiPFullScreenPrimary ? 52 : (isMiniTile ? 8 : 12)
        let hudTrailingPad: CGFloat = isPiPFullScreenPrimary ? (pipTrailingClearance + 12) : (isMiniTile ? 8 : 12)
        let hudTopPad: CGFloat = isPiPFullScreenPrimary ? max(stageTopInset, 40) : (isMiniTile ? 8 : 12)
        let hudBottomPad: CGFloat = isPiPFullScreenPrimary ? 40 : (isMiniTile ? 8 : 12)

        let logoDimension: CGFloat = isHeroTile ? 38 : (isCompactTile ? (isMiniTile ? 22 : 26) : 32)
        let titleFontSize: CGFloat = isHeroTile ? 19 : (isCompactTile ? (isMiniTile ? 12.5 : 14) : 16)
        let subtitleFontSize: CGFloat = isHeroTile ? 14 : (isCompactTile ? (isMiniTile ? 10.5 : 11.5) : 13)

        ZStack {
            Color.black

            if let player = item.player {
                DragonetPlayerPlayer(player: player)
                    .frame(width: tileWidth, height: tileHeight)
                    .clipped()
            }

            // Artwork backdrop & spinner while loading or before first video frame renders
            if (!item.hasRenderedVideo || item.isLoading) && item.errorMessage == nil {
                loadingBackdropView(tileWidth: tileWidth, tileHeight: tileHeight, isCompact: isCompactTile)
                    .frame(width: tileWidth, height: tileHeight)
                    .clipped()
                    .transition(.opacity)
            }

            // Mid-stream buffering indicator (minimal corner spinner)
            if item.hasRenderedVideo && item.isBuffering && item.errorMessage == nil {
                VStack {
                    HStack {
                        Spacer()
                        ProgressView()
                            .scaleEffect(isMiniTile ? 0.75 : 1.0)
                            .tint(.white)
                            .padding(isMiniTile ? 7 : 10)
                            .background(Circle().fill(TVQuickSwitchPalette.slateElevatedFill))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                    }
                    .padding(.top, hudTopPad)
                    .padding(.trailing, hudTrailingPad)
                    Spacer()
                }
            }

            // Error state
            if let err = item.errorMessage {
                VStack(spacing: isMiniTile ? 6 : 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: isMiniTile ? 20 : 28, weight: .bold))
                        .foregroundStyle(TVQuickSwitchPalette.amberBright)
                    Text(err)
                        .font(.system(size: isMiniTile ? 12 : 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text("Click to Retry")
                        .font(.system(size: isMiniTile ? 10.5 : 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1)
                }
                .padding(isMiniTile ? 10 : 16)
                .frame(width: tileWidth, height: tileHeight)
                .background(Color.black.opacity(0.82))
            }

            // Minimal persistent audio pill when overlays are hidden so scores stay unobstructed
            if !showMetadataOverlay && isActiveAudio && totalStreams > 1 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: isAllPaused ? "pause.fill" : "speaker.wave.2.fill")
                                .font(.system(size: isMiniTile ? 10.5 : 12, weight: .bold))
                            if !audioFollowsFocus {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: isMiniTile ? 9 : 10, weight: .bold))
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, isMiniTile ? 8 : 10)
                        .padding(.vertical, isMiniTile ? 5 : 6)
                        .background(
                            Capsule().fill(
                                LinearGradient(
                                    colors: activeAudioBadgeGradient,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        )
                        .overlay(
                            Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 6, x: 0, y: 2)
                    }
                    .padding(.leading, hudLeadingPad)
                    .padding(.trailing, hudTrailingPad)
                    .padding(.bottom, hudBottomPad)
                }
                .transition(.opacity)
            }

            // Rich Metadata & Action Hint Overlay (auto-fades during passive watching, strictly constrained inside tile)
            if showMetadataOverlay && item.errorMessage == nil {
                VStack(spacing: 0) {
                    // Top Badges (Primary / Quick Promotion Hint)
                    HStack(spacing: 6) {
                        if layoutMode.usesPrimaryStage && isPrimary && totalStreams > 1 {
                            Text("PRIMARY")
                                .font(.system(size: isMiniTile ? 9.5 : 11, weight: .heavy))
                                .tracking(0.5)
                                .lineLimit(1)
                                .foregroundStyle(.white)
                                .padding(.horizontal, isMiniTile ? 8 : 10)
                                .padding(.vertical, isMiniTile ? 4 : 5)
                                .background(
                                    Capsule().fill(
                                        LinearGradient(
                                            colors: TVQuickSwitchPalette.electricBlueGradient,
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                )
                                .overlay(
                                    Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.45), radius: 5, x: 0, y: 2)
                        } else if isFocusedTile && totalStreams > 1 {
                            let hintText: String = {
                                if layoutMode.usesPrimaryStage {
                                    return "Click for Primary"
                                }
                                return isCompactTile ? "Click to Focus" : "Click to Focus • Hold for Options"
                            }()

                            Text(hintText)
                                .font(.system(size: isMiniTile ? 10 : 11.5, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(.white)
                                .padding(.horizontal, isMiniTile ? 8 : 11)
                                .padding(.vertical, isMiniTile ? 4 : 5)
                                .background(Capsule().fill(TVQuickSwitchPalette.slateElevatedFill))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
                                .shadow(color: .black.opacity(0.5), radius: 5, x: 0, y: 2)
                        }

                        Spacer(minLength: 4)

                        if isAllPaused {
                            HStack(spacing: 4) {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: isMiniTile ? 9.5 : 11, weight: .bold))
                                if !isMiniTile {
                                    Text("Paused")
                                        .font(.system(size: 11, weight: .bold))
                                        .lineLimit(1)
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, isMiniTile ? 7 : 10)
                            .padding(.vertical, isMiniTile ? 4 : 5)
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: TVQuickSwitchPalette.amberGradient,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            )
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                            .shadow(color: .black.opacity(0.5), radius: 5, x: 0, y: 2)
                            .fixedSize()
                        }
                    }
                    .padding(.top, hudTopPad)
                    .padding(.leading, hudLeadingPad)
                    .padding(.trailing, hudTrailingPad)

                    Spacer(minLength: 4)

                    // High-contrast floating metadata platter & active audio pill (strictly bounded inside tile width)
                    HStack(alignment: .bottom, spacing: isMiniTile ? 6 : 10) {
                        HStack(spacing: isMiniTile ? 6 : 10) {
                            ChannelImageView(
                                baseUrl: serverURL,
                                apiKey: authToken,
                                channelId: item.channel.id
                            )
                            .frame(width: logoDimension, height: logoDimension)
                            .cornerRadius(isMiniTile ? 4 : 6)

                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(item.program?.name ?? item.channel.name)
                                    .font(.system(size: titleFontSize, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                HStack(spacing: 4) {
                                    if let num = item.channel.number, !num.isEmpty {
                                        Text(num)
                                            .font(.system(size: subtitleFontSize, weight: .heavy))
                                            .foregroundStyle(TVQuickSwitchPalette.electricBlueBright)
                                            .lineLimit(1)
                                            .fixedSize()
                                    }
                                    Text(item.channel.name)
                                        .font(.system(size: subtitleFontSize, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.9))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                            }
                            .frame(minWidth: 0, alignment: .leading)
                        }
                        .padding(.horizontal, isMiniTile ? 8 : 12)
                        .padding(.vertical, isMiniTile ? 5 : 8)
                        .background(
                            RoundedRectangle(cornerRadius: isMiniTile ? 10 : 14, style: .continuous)
                                .fill(TVQuickSwitchPalette.slateElevatedFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: isMiniTile ? 10 : 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 8, x: 0, y: 3)

                        Spacer(minLength: 4)

                        if isActiveAudio {
                            HStack(spacing: 5) {
                                Image(systemName: audioFollowsFocus ? "speaker.wave.2.fill" : "lock.fill")
                                    .font(.system(size: isMiniTile ? 11 : 12.5, weight: .bold))
                                if !isCompactTile {
                                    Text(audioFollowsFocus ? "AUDIO" : "LOCKED")
                                        .font(.system(size: 10.5, weight: .heavy))
                                        .tracking(0.4)
                                        .lineLimit(1)
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, isCompactTile ? 8 : 11)
                            .padding(.vertical, isMiniTile ? 5 : 7)
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: activeAudioBadgeGradient,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.55), radius: 8, x: 0, y: 3)
                            .fixedSize()
                        }
                    }
                    .padding(.leading, hudLeadingPad)
                    .padding(.trailing, hudTrailingPad)
                    .padding(.bottom, hudBottomPad)
                    .padding(.top, isMiniTile ? 8 : 14)
                    .background(
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.58)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .frame(width: tileWidth, height: tileHeight)
                .transition(.opacity)
            }

            // Safe inset focus ring for full-bleed PiP Primary stream so focus never clips against screen edges
            if isPiPFullScreenPrimary && isFocusedTile {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.75), lineWidth: 3)
                    .padding(.top, hudTopPad - 10)
                    .padding(.bottom, hudBottomPad - 10)
                    .padding(.leading, hudLeadingPad - 10)
                    .padding(.trailing, hudTrailingPad - 4)
            }
        }
        .frame(width: tileWidth, height: tileHeight)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderStrokeColor, lineWidth: borderLineWidth)
        )
        .animation(.easeInOut(duration: 0.25), value: showMetadataOverlay)
        .animation(.easeInOut(duration: 0.3), value: item.hasRenderedVideo)
    }

    private func loadingBackdropView(tileWidth: CGFloat, tileHeight: CGFloat, isCompact: Bool) -> some View {
        let cleanServer = serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL
        let targetId = item.program?.id ?? item.channel.id
        let imageURL = URL(string: "\(cleanServer)/Items/\(targetId)/Images/Primary?api_key=\(authToken)&maxWidth=960&quality=80")
        let logoSize: CGFloat = isCompact ? 42 : 68

        return ZStack {
            Color.black

            if !cleanServer.isEmpty {
                CachedAsyncImage(url: imageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: tileWidth, height: tileHeight)
                            .clipped()
                            .overlay(Color.black.opacity(0.5))
                    default:
                        Color.white.opacity(0.05)
                    }
                }
                .frame(width: tileWidth, height: tileHeight)
                .clipped()
            }

            VStack(spacing: isCompact ? 8 : 12) {
                ChannelImageView(
                    baseUrl: serverURL,
                    apiKey: authToken,
                    channelId: item.channel.id
                )
                .frame(width: logoSize, height: logoSize)
                .shadow(color: .black.opacity(0.8), radius: 8)

                ProgressView()
                    .scaleEffect(isCompact ? 0.85 : 1.0)
                    .tint(.white)
            }
        }
        .frame(width: tileWidth, height: tileHeight)
        .clipped()
    }

    @ViewBuilder
    private var tileContextMenuItems: some View {
        if totalStreams > 1 {
            if !layoutMode.usesPrimaryStage || !isPrimary {
                Button(action: onPromotePrimary) {
                    Label("Set as Primary Stream", systemImage: "sidebar.trailing")
                }
            }
            if layoutMode.usesPrimaryStage {
                Button(action: onSwitchToGrid) {
                    Label("Switch to Equal Grid", systemImage: "square.grid.2x2")
                }
            }
        }

        Button(action: onSwapChannel) {
            Label("Quick Switch Channel…", systemImage: "rectangle.stack.badge.play")
        }

        if totalStreams < 6 {
            Button(action: onAddChannel) {
                Label("Add Another Channel…", systemImage: "plus.rectangle.on.rectangle")
            }
        }

        Button(action: onToggleAudioLock) {
            Label(
                audioFollowsFocus ? "Lock Audio to This Stream" : "Enable Follow-Focus Audio",
                systemImage: audioFollowsFocus ? "lock.fill" : "speaker.wave.2.fill"
            )
        }

        Button(action: onWatchFullScreen) {
            Label("Watch Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
        }

        if layoutMode == .grid && totalStreams > 1 {
            if index > 0 {
                Button(action: onMoveEarlier) {
                    Label("Move Earlier", systemImage: "arrow.left")
                }
            }
            if index < totalStreams - 1 {
                Button(action: onMoveLater) {
                    Label("Move Later", systemImage: "arrow.right")
                }
            }
        }

        if item.errorMessage != nil {
            Button(action: onRetry) {
                Label("Retry Stream", systemImage: "arrow.clockwise")
            }
        }

        if totalStreams > 1 {
            Button(role: .destructive, action: onRemove) {
                Label("Remove Stream", systemImage: "trash")
            }
        }
    }
}

