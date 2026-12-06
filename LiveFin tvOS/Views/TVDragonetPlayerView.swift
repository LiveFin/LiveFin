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

struct TVDragonetPlayerView: View {
    let initialChannel: JFChannel
    var customPlayer: AVPlayer? = nil
    var initialChannels: [JFChannel] = []
    var initialPrograms: [String: JFProgram] = [:]
    var onMinimize: (() -> Void)? = nil
    var onChannelChanged: ((JFChannel) -> Void)? = nil
    
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    
    @State private var currentChannel: JFChannel
    @State private var channels: [JFChannel] = []
    @State private var channelPrograms: [String: JFProgram] = [:]
    @State private var player: AVPlayer?
    @State private var errorMessage: String? = nil
    @State private var isBuffering = true
    @State private var hasRenderedVideo = false
    @State private var lastPlaybackTime: CMTime = .invalid
    
    @State private var controlsVisible = true
    @State private var isPlaying = true
    @State private var showMultiView = false
    @State private var showChannelPicker = false
    @State private var showChannelDrawer = false
    @State private var showSettingsPanel = false
    @State private var onRequestPiP = false
    @State private var isNativePiPActive = false
    @State private var hideControlsTask: Task<Void, Never>?
    @FocusState private var focusedTarget: DragonetFocusTarget?
    @FocusState private var focusedChannelId: String?
    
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
        onChannelChanged: ((JFChannel) -> Void)? = nil
    ) {
        self.initialChannel = channel
        self.customPlayer = customPlayer
        self.initialChannels = initialChannels
        self.initialPrograms = initialPrograms
        self.onMinimize = onMinimize
        self.onChannelChanged = onChannelChanged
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
                DragonetPlayerPlayer(
                    player: player,
                    onSelectPress: {
                        if !controlsVisible && !showChannelDrawer {
                            showControls()
                        }
                    },
                    onSwipeDown: {
                        if !showChannelDrawer {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                showChannelDrawer = true
                            }
                            controlsVisible = false
                            hideControlsTask?.cancel()
                            focusedTarget = nil
                            focusedChannelId = currentChannel.id
                        }
                    },
                    onSwipeUp: {
                        if showChannelDrawer {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                showChannelDrawer = false
                            }
                            showControls()
                        }
                    },
                    onPiPStatusChanged: { isActive in
                        isNativePiPActive = isActive
                    },
                    onRequestPiP: $onRequestPiP
                )
                .ignoresSafeArea()
                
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
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            showChannelDrawer = true
                        }
                        controlsVisible = false
                        hideControlsTask?.cancel()
                        focusedTarget = nil
                        focusedChannelId = currentChannel.id
                    } else {
                        showControls()
                    }
                }
                .opacity(controlsVisible || showSettingsPanel || showChannelPicker || showChannelDrawer ? 0 : 1)
                .allowsHitTesting(!controlsVisible && !showSettingsPanel && !showChannelPicker && !showChannelDrawer)
                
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
                    .opacity(controlsVisible && !showChannelDrawer ? 1 : 0)
                    .allowsHitTesting(controlsVisible && !showChannelDrawer)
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
            if !controlsVisible && !showChannelDrawer {
                showControls()
            }
        }
        .onMoveCommand { direction in
            if !showChannelDrawer {
                if direction == .down {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        showChannelDrawer = true
                    }
                    controlsVisible = false
                    hideControlsTask?.cancel()
                    focusedTarget = nil
                    focusedChannelId = currentChannel.id
                } else if !controlsVisible {
                    showControls()
                }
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
            if !showChannelDrawer {
                showControls()
            }
        }
        .onChange(of: focusedTarget) { _, newTarget in
            if controlsVisible && newTarget != nil && newTarget != .background && !showChannelDrawer {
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
            if oldId != newId {
                detachTimeObserver()
                player?.pause()
                appState.stopEPGPolling()
                Task {
                    appState.reportPlaybackStopped(itemId: oldId, positionTicks: 0)
                    await MainActor.run {
                        self.player = nil
                        self.errorMessage = nil
                        self.isBuffering = true
                        self.hasRenderedVideo = false
                        self.isAtLiveEdge = true
                        self.lastPlaybackTime = .invalid
                        self.showSettingsPanel = false
                    }
                    await fetchAiringPrograms()
                    await setupPlayer()
                }
            }
        }
        .onChange(of: appState.currentProgramId) { _, _ in
            Task {
                await fetchAiringPrograms()
            }
        }
        .onDisappear {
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
            guard let player = player else { return }
            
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
        .onChange(of: showMultiView) { _, isShowing in
            if isShowing {
                player?.pause()
            } else {
                if isPlaying {
                    player?.play()
                }
            }
        }
        .fullScreenCover(isPresented: $showMultiView) {
            TVMultiViewPlayerView(
                channel: currentChannel,
                program: channelPrograms[currentChannel.id],
                availableChannels: channels,
                channelPrograms: channelPrograms,
                onSelectStreamToKeep: { selectedChannel in
                    self.currentChannel = selectedChannel
                    self.onChannelChanged?(selectedChannel)
                }
            )
            .environmentObject(appState)
        }
        .sheet(isPresented: $showChannelPicker) {
            TVLiveChannelPickerView(appState: appState) { selectedChannel in
                self.switchChannel(to: selectedChannel)
                self.showControls()
            }
        }
    }
    
    private func showControls() {
        withAnimation(.easeOut(duration: 0.25)) {
            controlsVisible = true
        }
        focusedTarget = .playPause
        resetHideTimer()
    }
    
    private func handleBackExit() {
        if showChannelDrawer {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                showChannelDrawer = false
            }
            showControls()
            return
        }
        if showSettingsPanel {
            withAnimation(.spring()) { showSettingsPanel = false }
            showControls()
            return
        }
        if showChannelPicker {
            showChannelPicker = false
            showControls()
            return
        }
        if showMultiView {
            showMultiView = false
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
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                showChannelDrawer = false
            }
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            showChannelDrawer = false
        }
        self.currentChannel = channel
        self.onChannelChanged?(channel)
    }
    
    private func setupPlayer() async {
        appState.reportPlaybackStart(itemId: currentChannel.id)
        appState.startEPGPolling(for: currentChannel.id)
        
        guard player == nil else {
            attachTimeObserver()
            loadMediaSelectionOptions()
            return
        }
        
        // If parent coordinator manages player creation, wait for customPlayer
        if onMinimize != nil && customPlayer == nil {
            return
        }
        
        await MainActor.run {
            self.hasRenderedVideo = false
            self.isBuffering = true
            self.isAtLiveEdge = true
            self.streamStartAbsoluteDate = Date()
        }
        
        let resolved = await JFOpenLiveStreamService.resolveStreamURLWithSession(
            appState: appState,
            channelId: currentChannel.id,
            debug: true
        )
        
        guard let urlString = resolved.url, let url = URL(string: urlString) else {
            await MainActor.run {
                self.errorMessage = "Failed to load channel stream."
                self.isBuffering = false
            }
            return
        }
        
        await MainActor.run {
            let newPlayer = AVPlayer(url: url)
            self.player = newPlayer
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
        guard !showSettingsPanel && !showChannelPicker && !showChannelDrawer else { return }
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
    
    private var settingsPanel: some View {
        HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 30) {
                HStack {
                    Label("Live Stream Settings", systemImage: "slider.horizontal.3")
                        .font(.title2.bold())
                    Spacer()
                    Button(action: {
                        withAnimation(.spring()) {
                            showSettingsPanel = false
                        }
                        showControls()
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 20, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.card)
                }
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        // Audio Selection
                        if !audibleOptions.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Audio Track")
                                    .font(.headline)
                                    .foregroundColor(.white.opacity(0.8))
                                
                                ForEach(audibleOptions, id: \.self) { option in
                                    let isSelected = selectedAudibleOption == option
                                    Button(action: {
                                        if let g = audibleGroup {
                                            player?.currentItem?.select(option, in: g)
                                            selectedAudibleOption = option
                                            resetHideTimer()
                                        }
                                    }) {
                                        HStack {
                                            Text(option.displayName)
                                                .foregroundColor(.white)
                                            Spacer()
                                            if isSelected {
                                                Image(systemName: "checkmark")
                                                    .foregroundColor(.blue)
                                                    .bold()
                                            }
                                        }
                                        .padding(.horizontal, 20)
                                        .frame(height: 50)
                                    }
                                    .buttonStyle(.card)
                                }
                            }
                        }
                        
                        // Subtitles Selection
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Subtitles")
                                .font(.headline)
                                .foregroundColor(.white.opacity(0.8))
                            
                            let isOffSelected = selectedLegibleOption == nil
                            Button(action: {
                                if let g = legibleGroup {
                                    player?.currentItem?.select(nil, in: g)
                                    selectedLegibleOption = nil
                                    resetHideTimer()
                                }
                            }) {
                                HStack {
                                    Text("Off")
                                        .foregroundColor(.white)
                                    Spacer()
                                    if isOffSelected {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(.blue)
                                            .bold()
                                    }
                                }
                                .padding(.horizontal, 20)
                                .frame(height: 50)
                            }
                            .buttonStyle(.card)
                            
                            ForEach(legibleOptions, id: \.self) { option in
                                let isSelected = selectedLegibleOption == option
                                Button(action: {
                                    if let g = legibleGroup {
                                        player?.currentItem?.select(option, in: g)
                                        selectedLegibleOption = option
                                        resetHideTimer()
                                    }
                                }) {
                                    HStack {
                                        Text(option.displayName)
                                            .foregroundColor(.white)
                                        Spacer()
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .foregroundColor(.blue)
                                                .bold()
                                    }
                                }
                                .padding(.horizontal, 20)
                                .frame(height: 50)
                            }
                            .buttonStyle(.card)
                        }
                    }
                }
                .padding(.trailing, 10)
            }
        }
        .padding(50)
        .frame(width: 620)
        .background(Color.black.opacity(0.95))
        .shadow(color: .black.opacity(0.5), radius: 20)
    }
    .ignoresSafeArea()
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
                        withAnimation(.spring()) {
                            showSettingsPanel = true
                            controlsVisible = false
                            focusedTarget = nil
                        }
                        hideControlsTask?.cancel()
                    }) {
                        Image(systemName: (selectedLegibleOption != nil) ? "captions.bubble.fill" : "captions.bubble")
                            .font(.system(size: 24))
                            .frame(width: 54, height: 54)
                    }
                    .buttonStyle(.card)
                    .focused($focusedTarget, equals: .captions)
                    
                    // Quick Switch drawer toggle (matching iOS channel button function)
                    Button(action: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            showChannelDrawer.toggle()
                        }
                        if showChannelDrawer {
                            controlsVisible = false
                            hideControlsTask?.cancel()
                            focusedTarget = nil
                            focusedChannelId = currentChannel.id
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
                        showMultiView = true
                        controlsVisible = false
                        focusedTarget = nil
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
            
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    HStack(spacing: 10) {
                        Image(systemName: "rectangle.stack.badge.play")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.accentColor)
                        
                        Text("Quick Switch")
                            .font(.headline.weight(.bold))
                            .foregroundColor(.white)
                    }
                    
                    Spacer()
                    
                    HStack(spacing: 16) {
                        Button(action: {
                            showChannelDrawer = false
                            showChannelPicker = true
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "list.bullet")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("All Channels")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundColor(.white.opacity(0.8))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(TVClearButtonStyle())

                        Button(action: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                showChannelDrawer = false
                            }
                            showControls()
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 14, weight: .bold))
                                Text("Close")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundColor(.white.opacity(0.8))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(TVClearButtonStyle())
                    }
                }
                .padding(.horizontal, 36)
                .padding(.top, 18)
                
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
                                                Color.white.opacity(0.08)
                                            }
                                        }
                                        .frame(width: 260, height: 146)
                                        .clipped()
                                        
                                        LinearGradient(
                                            colors: [.clear, Color.black.opacity(0.85)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                        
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
                                                                .font(.system(size: 11, weight: .semibold))
                                                                .foregroundColor(.white.opacity(0.7))
                                                        }
                                                        Text(ch.name)
                                                            .font(.system(size: 11, weight: .medium))
                                                            .foregroundColor(.white.opacity(0.85))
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
                    .frame(height: 195)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            proxy.scrollTo(currentChannel.id, anchor: .center)
                        }
                    }
                    .onChange(of: showChannelDrawer) { _, isShown in
                        if isShown {
                            focusedChannelId = currentChannel.id
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                proxy.scrollTo(currentChannel.id, anchor: .center)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 20)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.black.opacity(0.88))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1.2)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 48)
            .padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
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
                            isFocused ? Color.white : (isCurrent ? Color.accentColor : Color.white.opacity(0.2)),
                            lineWidth: isFocused ? 4 : (isCurrent ? 2.5 : 1)
                        )
                )
                .scaleEffect(isFocused ? 1.08 : (configuration.isPressed ? 0.96 : 1.0))
                .shadow(
                    color: isFocused ? Color.white.opacity(0.4) : (isCurrent ? Color.accentColor.opacity(0.35) : Color.black.opacity(0.3)),
                    radius: isFocused ? 14 : 6,
                    x: 0,
                    y: isFocused ? 6 : 2
                )
                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isFocused)
        }
    }
}

struct JFItemsResponse: Decodable {
    let Items: [JFItemDto]
}

struct TVLiveChannelPickerView: View {
    @ObservedObject var appState: AppState
    var onSelect: (JFChannel) -> Void
    
    @State private var channels: [JFItemDto] = []
    @State private var isLoading = true
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView().scaleEffect(1.5)
                } else {
                    List(channels, id: \.Id) { item in
                        Button {
                            let dict: [String: Any] = ["Id": item.Id, "Name": item.Name]
                            if let channel = JFChannel(json: dict) {
                                onSelect(channel)
                            }
                            dismiss()
                        } label: {
                            HStack(spacing: 16) {
                                ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: item.Id)
                                    .frame(width: 80, height: 45)
                                    .cornerRadius(8)
                                Text(item.Name).font(.headline)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Select Channel")
            .task { await fetchChannels() }
        }
    }
    
    private func fetchChannels() async {
        if let url = URL(string: "\(appState.serverURL)/LiveTv/Channels?api_key=\(appState.apiKey)"),
           let (data, _) = try? await URLSession.shared.data(from: url) {
            let response = try? JSONDecoder().decode(JFItemsResponse.self, from: data)
            self.channels = response?.Items ?? []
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

// MARK: - MultiView State & ViewModel (Matching iOS DragonetMultiViewModel)

@MainActor
class TVMultiViewModel: ObservableObject {
    struct StreamItem: Identifiable {
        let id = UUID()
        let player: AVPlayer
        let channel: JFChannel
        let program: JFProgram?
    }
    
    @Published var activeStreams: [StreamItem] = []
    @Published var activeAudioIndex: Int = 0
    @Published var isBufferingMap: [UUID: Bool] = [:]
    
    private var streamEndTokens: [UUID: Any] = [:]
    private var itemObservers: [UUID: NSKeyValueObservation] = [:]
    
    func cleanup() {
        for item in activeStreams {
            item.player.pause()
            item.player.replaceCurrentItem(with: nil)
        }
        activeStreams.removeAll()
        itemObservers.removeAll()
        streamEndTokens.removeAll()
    }
    
    func addStream(channel: JFChannel, program: JFProgram?, appState: AppState) async {
        guard activeStreams.count < 4 else { return }
        
        let resolved = await JFOpenLiveStreamService.resolveStreamURLWithSession(
            appState: appState,
            channelId: channel.id,
            debug: true
        )
        guard let urlString = resolved.url, let url = URL(string: urlString) else { return }
        
        let newPlayer = AVPlayer(url: url)
        newPlayer.isMuted = (activeStreams.count != activeAudioIndex)
        newPlayer.play()
        
        let item = StreamItem(player: newPlayer, channel: channel, program: program)
        activeStreams.append(item)
    }
    
    func removeStream(at index: Int) {
        guard activeStreams.indices.contains(index) else { return }
        let removed = activeStreams.remove(at: index)
        removed.player.pause()
        removed.player.replaceCurrentItem(with: nil)
        
        if activeAudioIndex >= activeStreams.count {
            activeAudioIndex = max(0, activeStreams.count - 1)
        }
        updateAudioRouting()
    }
    
    func setAudioFocus(index: Int) {
        guard activeStreams.indices.contains(index) else { return }
        activeAudioIndex = index
        updateAudioRouting()
    }
    
    private func updateAudioRouting() {
        for (i, stream) in activeStreams.enumerated() {
            stream.player.isMuted = (i != activeAudioIndex)
        }
    }
}

struct TVMultiViewPlayerView: View {
    let channel: JFChannel
    let program: JFProgram?
    let availableChannels: [JFChannel]
    let channelPrograms: [String: JFProgram]
    let onSelectStreamToKeep: (JFChannel) -> Void
    
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var multiVM = TVMultiViewModel()
    @State private var showChannelPickerSheet = false
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            if multiVM.activeStreams.isEmpty {
                ProgressView().scaleEffect(2).tint(.white)
            } else {
                let count = multiVM.activeStreams.count
                if count == 1 {
                    streamTile(index: 0)
                } else if count == 2 {
                    HStack(spacing: 12) {
                        streamTile(index: 0)
                        streamTile(index: 1)
                    }
                    .padding(20)
                } else if count == 3 {
                    HStack(spacing: 12) {
                        streamTile(index: 0)
                        VStack(spacing: 12) {
                            streamTile(index: 1)
                            streamTile(index: 2)
                        }
                    }
                    .padding(20)
                } else {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            streamTile(index: 0)
                            streamTile(index: 1)
                        }
                        HStack(spacing: 12) {
                            streamTile(index: 2)
                            streamTile(index: 3)
                        }
                    }
                    .padding(20)
                }
            }
            
            VStack {
                HStack(spacing: 16) {
                    if multiVM.activeStreams.count < 4 {
                        Button(action: {
                            showChannelPickerSheet = true
                        }) {
                            Label("Add Channel", systemImage: "plus")
                                .font(.callout.bold())
                                .padding(.horizontal, 14)
                                .frame(height: 48)
                        }
                        .buttonStyle(.card)
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        dismissMultiView()
                    }) {
                        Label("Done", systemImage: "xmark")
                            .font(.callout.bold())
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                    }
                    .buttonStyle(.card)
                }
                .padding(.horizontal, 50)
                .padding(.top, 40)
                
                Spacer()
            }
        }
        .task {
            await multiVM.addStream(channel: channel, program: program, appState: appState)
        }
        .onExitCommand {
            dismissMultiView()
        }
        .sheet(isPresented: $showChannelPickerSheet) {
            TVLiveChannelPickerView(appState: appState) { selectedChannel in
                let prog = channelPrograms[selectedChannel.id]
                Task {
                    await multiVM.addStream(channel: selectedChannel, program: prog, appState: appState)
                }
            }
        }
    }
    
    @ViewBuilder
    private func streamTile(index: Int) -> some View {
        if multiVM.activeStreams.indices.contains(index) {
            let item = multiVM.activeStreams[index]
            let isFocusedAudio = (multiVM.activeAudioIndex == index)
            
            Button(action: {
                multiVM.setAudioFocus(index: index)
            }) {
                ZStack(alignment: .bottomLeading) {
                    DragonetPlayerPlayer(player: item.player)
                        .ignoresSafeArea()
                    
                    HStack(spacing: 12) {
                        ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: item.channel.id)
                            .frame(width: 44, height: 44)
                            .cornerRadius(6)
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.program?.name ?? item.channel.name)
                                .font(.headline)
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(item.channel.name)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.8))
                        }
                        
                        Spacer()
                        
                        if isFocusedAudio {
                            Image(systemName: "speaker.wave.2.fill")
                                .foregroundColor(.blue)
                                .font(.title3)
                        }
                    }
                    .padding(14)
                    .background(Color.black.opacity(0.65))
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isFocusedAudio ? Color.blue : Color.white.opacity(0.3), lineWidth: isFocusedAudio ? 4 : 1)
                )
            }
            .buttonStyle(TVClearButtonStyle())
        }
    }
    
    private func dismissMultiView() {
        if let focused = multiVM.activeStreams.indices.contains(multiVM.activeAudioIndex) ? multiVM.activeStreams[multiVM.activeAudioIndex] : multiVM.activeStreams.first {
            onSelectStreamToKeep(focused.channel)
        }
        multiVM.cleanup()
        dismiss()
    }
}
