//
//  TVRootView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/17/26.
//

import SwiftUI
import AVKit
import Combine

/// Manages global playback state across tvOS, enabling Picture-in-Picture / MiniPlayer
/// multitasking mode when the user backs out of full-screen video to navigate the app.
@MainActor
final class GlobalPlayerCoordinator: ObservableObject {
    @Published var activeChannel: JFChannel?
    @Published var player: AVPlayer?
    @Published var isFullScreen: Bool = false
    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = false
    @Published var errorMessage: String? = nil
    
    private var timeObserverToken: Any?
    private var hasAutoLaunched: Bool = false

    func startChannelPlayback(_ channel: JFChannel, appState: AppState, fullScreen: Bool = true) {
        UserDefaults.standard.set(channel.id, forKey: "lastWatchedChannelId")
        UserDefaults.standard.set(channel.name, forKey: "lastWatchedChannelName")
        
        if activeChannel?.id == channel.id && player != nil {
            isFullScreen = fullScreen
            player?.play()
            isPlaying = true
            return
        }

        cleanup(appState: appState)
        self.activeChannel = channel
        self.isFullScreen = fullScreen
        self.isBuffering = true
        self.errorMessage = nil

        Task {
            await appState.reportPlaybackStart(itemId: channel.id)
            appState.startEPGPolling(for: channel.id)
            
            let resolved = await JFOpenLiveStreamService.resolveStreamURLWithSession(
                appState: appState,
                channelId: channel.id,
                debug: true
            )
            
            guard let urlString = resolved.url, let url = URL(string: urlString) else {
                await MainActor.run {
                    self.errorMessage = "Unable to resolve stream."
                    self.isBuffering = false
                }
                return
            }
            
            await MainActor.run {
                let newPlayer = AVPlayer(url: url)
                self.player = newPlayer
                newPlayer.play()
                self.isPlaying = true
                self.isBuffering = false
            }
        }
    }

    func suppressAutoLaunch() {
        hasAutoLaunched = true
    }

    func autoLaunchLastWatchedIfNeeded(channels: [JFChannel], appState: AppState) {
        guard !hasAutoLaunched, !channels.isEmpty else { return }
        hasAutoLaunched = true
        
        let lastId = UserDefaults.standard.string(forKey: "lastWatchedChannelId")
        let targetChannel: JFChannel
        
        if let lastId = lastId, let matched = channels.first(where: { $0.id == lastId }) {
            targetChannel = matched
        } else if let firstFavorite = channels.first(where: { $0.isFavorite }) {
            targetChannel = firstFavorite
        } else if let first = channels.first {
            targetChannel = first
        } else {
            return
        }
        
        startChannelPlayback(targetChannel, appState: appState, fullScreen: true)
    }

    func returnToFullScreen() {
        withAnimation(.easeInOut(duration: 0.25)) {
            self.isFullScreen = true
        }
    }

    func minimizeToPiP() {
        withAnimation(.easeInOut(duration: 0.25)) {
            self.isFullScreen = false
        }
    }

    func closePlayback(appState: AppState) {
        cleanup(appState: appState)
        withAnimation {
            self.activeChannel = nil
            self.player = nil
            self.isFullScreen = false
        }
    }

    private func cleanup(appState: AppState) {
        if let currentId = activeChannel?.id {
            player?.pause()
            appState.stopEPGPolling()
            Task {
                await appState.reportPlaybackStopped(itemId: currentId, positionTicks: 0)
            }
        }
        player = nil
    }
}

struct TVRootView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var homeVM = HomeViewModel()
    @StateObject private var coordinator = GlobalPlayerCoordinator()

    @State private var selectedTab: Int = 0
    @State private var deepLinkedProgram: JFProgram? = nil
    @State private var pendingDeepLink: TopShelfDeepLink? = nil

    var body: some View {
        Group {
            if appState.isLoggedIn {
                ZStack(alignment: .topTrailing) {
                    // Main App Navigation Shell
                    TabView(selection: $selectedTab) {
                        TVHomeView(deepLinkedProgram: $deepLinkedProgram)
                            .tabItem { Label("Home", systemImage: "house") }
                            .tag(0)

                        TVChannelsView()
                            .tabItem { Label("Channels", systemImage: "tv") }
                            .tag(1)

                        TVGuideView()
                            .tabItem { Label("Guide", systemImage: "calendar") }
                            .tag(2)
                            
                        TVLibraryView()
                            .tabItem { Label("Library", systemImage: "books.vertical") }
                            .tag(3)
                            
                        TVSettingsView()
                            .tabItem {
                                if let img = appState.userProfileImage {
                                    Image(uiImage: resizedTabBarImage(img))
                                    Text(appState.username.isEmpty ? "Profile" : appState.username)
                                } else {
                                    Image(systemName: "person.crop.circle")
                                    Text(appState.username.isEmpty ? "Profile" : appState.username)
                                }
                            }
                            .tag(4)
                    }
                    .environmentObject(homeVM)
                    .environmentObject(coordinator)
                    .disabled(coordinator.isFullScreen)

                    // Overlay / PiP Layer
                    if let channel = coordinator.activeChannel {
                        if coordinator.isFullScreen {
                            TVDragonetPlayerContainer(channel: channel, player: coordinator.player)
                                .environmentObject(appState)
                                .environmentObject(coordinator)
                                .environmentObject(homeVM)
                                .transition(.opacity)
                                .zIndex(100)
                        } else if let player = coordinator.player {
                            TVPiPOverlayView(channel: channel, player: player)
                                .environmentObject(appState)
                                .environmentObject(coordinator)
                                .padding(.trailing, 60)
                                .padding(.top, 40)
                                .focusSection()
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                                .zIndex(90)
                        }
                    }
                }
                .onPlayPauseCommand {
                    if coordinator.activeChannel != nil && !coordinator.isFullScreen {
                        coordinator.returnToFullScreen()
                    }
                }
                .task {
                    appState.syncTopShelfSession()
                    if let link = pendingDeepLink {
                        pendingDeepLink = nil
                        await executeTopShelfDeepLink(link)
                    }
                    guard homeVM.channels.isEmpty, !appState.serverURL.isEmpty else { return }
                    await homeVM.refresh(appState: appState, force: false)
                    coordinator.autoLaunchLastWatchedIfNeeded(channels: homeVM.channels, appState: appState)
                }
                .onChange(of: homeVM.channels.count) { _, _ in
                    coordinator.autoLaunchLastWatchedIfNeeded(channels: homeVM.channels, appState: appState)
                }
            } else {
                TVLoginView()
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
        .onChange(of: appState.isLoggedIn) { _, loggedIn in
            if loggedIn, let link = pendingDeepLink {
                pendingDeepLink = nil
                Task {
                    await executeTopShelfDeepLink(link)
                }
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        guard let deepLink = TopShelfDeepLink(url: url) else { return }
        coordinator.suppressAutoLaunch()

        if appState.isLoggedIn {
            Task {
                await executeTopShelfDeepLink(deepLink)
            }
        } else {
            pendingDeepLink = deepLink
        }
    }

    @MainActor
    private func executeTopShelfDeepLink(_ deepLink: TopShelfDeepLink) async {
        coordinator.suppressAutoLaunch()

        switch deepLink {
        case .playChannel(let channelId, let channelName, _):
            let resolvedChannel: JFChannel = {
                if let existing = homeVM.channels.first(where: { $0.id == channelId }) {
                    return existing
                }
                let fallbackName = channelName ?? appState.channelNames[channelId] ?? "Live TV"
                return JFChannel(id: channelId, name: fallbackName)
            }()
            coordinator.startChannelPlayback(resolvedChannel, appState: appState, fullScreen: true)

        case .openProgram(let programId, let channelId, let channelName, let programName):
            if coordinator.isFullScreen {
                coordinator.minimizeToPiP()
            }
            selectedTab = 0

            if let existing = homeVM.onNow.first(where: { $0.id == programId }) {
                deepLinkedProgram = existing
                return
            }

            if let fetched = await fetchFullProgram(programId: programId) {
                deepLinkedProgram = fetched
                return
            }

            var fallbackJSON: [String: Any] = [
                "Id": programId,
                "Name": programName ?? "Live Program"
            ]
            if let channelId, !channelId.isEmpty {
                fallbackJSON["ChannelId"] = channelId
            }
            if let channelName, !channelName.isEmpty {
                fallbackJSON["ChannelName"] = channelName
            }
            deepLinkedProgram = JFProgram(json: fallbackJSON)
        }
    }

    private func fetchFullProgram(programId: String) async -> JFProgram? {
        guard !appState.serverURL.isEmpty, !appState.accessToken.isEmpty else { return nil }
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard var components = URLComponents(string: "\(base)/LiveTv/Programs/\(programId)") else {
            return nil
        }
        if !appState.userID.isEmpty {
            components.queryItems = [URLQueryItem(name: "userId", value: appState.userID)]
        }
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(appState.getAuthorizationHeader(includeToken: true), forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            return JFProgram(json: json)
        } catch {
            return nil
        }
    }
    
    private func resizedTabBarImage(_ image: UIImage) -> UIImage {
        let targetSize = CGSize(width: 50, height: 50)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        
        let resizedImage = renderer.image { _ in
            let rect = CGRect(origin: .zero, size: targetSize)
            UIBezierPath(ovalIn: rect).addClip()
            image.draw(in: rect)
        }
        
        return resizedImage.withRenderingMode(.alwaysOriginal)
    }
}

struct TVPiPOverlayView: View {
    let channel: JFChannel
    let player: AVPlayer
    
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var coordinator: GlobalPlayerCoordinator
    @FocusState private var isFocused: Bool

    var body: some View {
        Button {
            coordinator.returnToFullScreen()
        } label: {
            ZStack(alignment: .bottomTrailing) {
                DragonetPlayerPlayer(player: player, canBecomeFocused: false)
                    .frame(width: 440, height: 247.5)
                    .background(Color.black)
                    .cornerRadius(16)
                
                if isFocused {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 14, weight: .bold))
                        Text("Full Screen")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.8)))
                    .padding(12)
                    .transition(.opacity)
                }
            }
            .frame(width: 440, height: 247.5)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isFocused ? Color.white : Color.white.opacity(0.2), lineWidth: isFocused ? 4 : 1)
            )
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .shadow(color: isFocused ? Color.white.opacity(0.35) : Color.black.opacity(0.4), radius: isFocused ? 16 : 8, x: 0, y: 6)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isFocused)
        }
        .buttonStyle(TVClearButtonStyle())
        .focused($isFocused)
    }
}

struct TVDragonetPlayerContainer: View {
    let channel: JFChannel
    let player: AVPlayer?
    
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var coordinator: GlobalPlayerCoordinator
    @EnvironmentObject var homeVM: HomeViewModel
    
    private var programMap: [String: JFProgram] {
        var map: [String: JFProgram] = [:]
        for prog in homeVM.onNow {
            if let cid = prog.channelId {
                map[cid] = prog
            }
        }
        return map
    }
    
    var body: some View {
        TVDragonetPlayerView(
            channel: channel,
            customPlayer: player,
            initialChannels: homeVM.channels,
            initialPrograms: programMap,
            onMinimize: {
                coordinator.minimizeToPiP()
            },
            onChannelChanged: { newChannel in
                coordinator.activeChannel = newChannel
                UserDefaults.standard.set(newChannel.id, forKey: "lastWatchedChannelId")
                UserDefaults.standard.set(newChannel.name, forKey: "lastWatchedChannelName")
            },
            onPlayerChanged: { newPlayer in
                if let newPlayer = newPlayer {
                    coordinator.player = newPlayer
                    coordinator.isPlaying = true
                    coordinator.isBuffering = false
                }
            }
        )
    }
}
