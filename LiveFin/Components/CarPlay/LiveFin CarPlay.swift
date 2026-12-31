//
//  LiveFin CarPlay.swift
//  LiveFin
//
//  Created by KPGamingz on 7/15/26.
//

import Foundation
import CarPlay
import AVFoundation
import CoreMedia
import MediaPlayer
import UIKit

class LiveFinCarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPSessionConfigurationDelegate {
    
    var interfaceController: CPInterfaceController?
    var player: AVPlayer?
    private var sessionConfiguration: CPSessionConfiguration?
    private weak var activeListItem: CPListItem?
    
    // Metadata refresh state
    private var metadataTask: Task<Void, Never>?
    private var currentPlayingChannel: LiveTvChannelDto?
    private var currentPlayingProgram: BaseItemDto?
    
    // Create a local AppState to restore session from Keychain
    let appState = AppState()
    
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        self.sessionConfiguration = CPSessionConfiguration(delegate: self)
        
        // 1. Configure Audio/Video Session for CarPlay Video
        configureAudioSession()
        
        // 2. Add the custom "Show Video on iPhone" Button
        let showOnIphoneButton = CPNowPlayingImageButton(image: UIImage(systemName: "iphone.badge.play") ?? UIImage()) { [weak self] _ in
            guard let self = self else { return }
            
            self.player?.pause()
            
            let userInfo: [String: Any] = [
                "channel": self.currentPlayingChannel as Any,
                "program": self.currentPlayingProgram as Any
            ]
            NotificationCenter.default.post(name: NSNotification.Name("LiveFinShowVideoOnIphone"), object: nil, userInfo: userInfo)
            
            self.interfaceController?.popTemplate(animated: true, completion: nil)
        }
        
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([showOnIphoneButton])
        setupRemoteCommands()
        
        let liveTvTemplate = createLiveTvTemplate()
        let tabBarTemplate = CPTabBarTemplate(templates: [liveTvTemplate])
        
        interfaceController.setRootTemplate(tabBarTemplate, animated: true, completion: nil)
        
        appState.restoreLogin()
        
        Task {
            await loadChannels(into: liveTvTemplate)
        }
    }
    
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        self.interfaceController = nil
        self.sessionConfiguration = nil
        self.activeListItem = nil
        self.player?.pause()
        self.player = nil
        self.metadataTask?.cancel()
        self.metadataTask = nil
        print("LiveFin disconnected from CarPlay.")
    }
    
    private func configureAudioSession() {
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo, options: [])
            try audioSession.setActive(true)
        } catch {
            do {
                try audioSession.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
                try audioSession.setActive(true)
            } catch {
                print("CarPlay: Failed to set audio session category - \(error)")
            }
        }
    }
    
    private func setupRemoteCommands() {
        let commandCenter = MPRemoteCommandCenter.shared()
        commandCenter.playCommand.removeTarget(nil)
        commandCenter.pauseCommand.removeTarget(nil)
        
        commandCenter.playCommand.addTarget { [weak self] event in
            self?.player?.play()
            return .success
        }
        
        commandCenter.pauseCommand.addTarget { [weak self] event in
            self?.player?.pause()
            return .success
        }
    }
    
    private func createLiveTvTemplate() -> CPListTemplate {
        let loadingItem = CPListItem(text: "Loading Channels...", detailText: nil)
        let section = CPListSection(items: [loadingItem], header: "Live TV", sectionIndexTitle: nil)
        
        let listTemplate = CPListTemplate(title: "Live TV", sections: [section])
        listTemplate.tabSystemItem = .mostRecent
        
        let barImage = UIImage(systemName: "play.tv.fill") ?? UIImage(systemName: "play.fill") ?? UIImage()
        let nowPlayingButton = CPBarButton(image: barImage) { [weak self] _ in
            guard let interfaceController = self?.interfaceController else { return }
            interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true) { _, error in
                if let error = error {
                    print("CarPlay: Failed to push Now Playing template - \(error)")
                }
            }
        }
        listTemplate.trailingNavigationBarButtons = [nowPlayingButton]
        
        return listTemplate
    }
    
    private func createJellyfinDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let c = try d.singleValueContainer()
            let s = try c.decode(String.self)
            let f1 = ISO8601DateFormatter()
            f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let dt = f1.date(from: s) { return dt }
            let f2 = ISO8601DateFormatter()
            f2.formatOptions = [.withInternetDateTime]
            if let dt2 = f2.date(from: s) { return dt2 }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Cannot parse date: \(s)")
        }
        return decoder
    }
    
    // Centers and fits the logo within a square CarPlay canvas while preserving its original aspect ratio
    private func formatCarPlayIcon(_ image: UIImage) -> UIImage {
        let canvasSize = CGSize(width: 44, height: 44)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = UIScreen.main.scale
        
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        return renderer.image { _ in
            let aspectWidth = canvasSize.width / image.size.width
            let aspectHeight = canvasSize.height / image.size.height
            let scale = min(aspectWidth, aspectHeight)
            
            let scaledWidth = image.size.width * scale
            let scaledHeight = image.size.height * scale
            
            let originX = (canvasSize.width - scaledWidth) / 2.0
            let originY = (canvasSize.height - scaledHeight) / 2.0
            
            image.draw(in: CGRect(x: originX, y: originY, width: scaledWidth, height: scaledHeight))
        }
    }
    
    private func loadChannels(into template: CPListTemplate) async {
        let serverURL = appState.serverURL
        let userId = appState.userID
        let accessToken = appState.accessToken
        
        guard !serverURL.isEmpty, !accessToken.isEmpty else {
            let emptyItem = CPListItem(text: "Not Logged In", detailText: "Please log in on your iPhone first.")
            template.updateSections([CPListSection(items: [emptyItem])])
            return
        }
        
        let cleanBaseURL = serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL
        guard let channelsUrl = URL(string: "\(cleanBaseURL)/LiveTv/Channels?userId=\(userId)&EnableTotalRecordCount=false") else { return }
        
        var channelsReq = URLRequest(url: channelsUrl)
        channelsReq.setValue(appState.getAuthorizationHeader(includeToken: true), forHTTPHeaderField: "Authorization")
        
        let now = Date()
        let end = now.addingTimeInterval(3600 * 2)
        let iso = ISO8601DateFormatter()
        iso.timeZone = TimeZone(secondsFromGMT: 0)
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        
        guard let programsUrl = URL(string: "\(cleanBaseURL)/LiveTv/Programs?userId=\(userId)&startDate=\(iso.string(from: now))&endDate=\(iso.string(from: end))&EnableTotalRecordCount=false") else { return }
        
        var programsReq = URLRequest(url: programsUrl)
        programsReq.setValue(appState.getAuthorizationHeader(includeToken: true), forHTTPHeaderField: "Authorization")
        
        do {
            async let channelsTask = URLSession.shared.data(for: channelsReq)
            async let programsTask = URLSession.shared.data(for: programsReq)
            
            let (channelsData, channelsResponseRaw) = try await channelsTask
            let (programsData, _) = try await programsTask
            
            if let httpChannels = channelsResponseRaw as? HTTPURLResponse, httpChannels.statusCode != 200 {
                let errorItem = CPListItem(text: "Server Error (\(httpChannels.statusCode))", detailText: "Could not fetch channel listing.")
                template.updateSections([CPListSection(items: [errorItem])])
                return
            }
            
            let decoder = createJellyfinDecoder()
            let channelsResponse = try decoder.decode(ChannelsResponse.self, from: channelsData)
            let programsResponse = (try? decoder.decode(ProgramsResponse.self, from: programsData)) ?? ProgramsResponse(items: [])
            
            guard let channels = channelsResponse.items, !channels.isEmpty else {
                let emptyItem = CPListItem(text: "No Channels Found", detailText: "Check your server tuners.")
                template.updateSections([CPListSection(items: [emptyItem])])
                return
            }
            
            var currentProgramsMap: [String: BaseItemDto] = [:]
            if let programs = programsResponse.items {
                for prog in programs {
                    guard let cid = prog.channelId else { continue }
                    if let start = prog.startDate, let end = prog.endDate {
                        if start <= now && now <= end {
                            currentProgramsMap[cid] = prog
                        }
                    }
                }
            }
            
            // Sort channels numerically
            let sortedChannels = channels.sorted { c1, c2 in
                let num1 = Double(c1.number ?? "") ?? 99999.0
                let num2 = Double(c2.number ?? "") ?? 99999.0
                return num1 < num2
            }
            
            // FIX #1: Break into multi-sections (chunks of 12) so CarPlay doesn't truncate at 13
            let chunkSize = 12
            let channelChunks = stride(from: 0, to: sortedChannels.count, by: chunkSize).map {
                Array(sortedChannels[$0..<min($0 + chunkSize, sortedChannels.count)])
            }
            
            var builtSections: [CPListSection] = []
            
            for (index, chunk) in channelChunks.enumerated() {
                let listItems = chunk.map { channel -> CPListItem in
                    let channelText = [channel.number, channel.name].compactMap { $0 }.joined(separator: " - ")
                    let activeProgram = currentProgramsMap[channel.id]
                    
                    var detailText = activeProgram?.name ?? "No Program Info"
                    if let subtitle = activeProgram?.episodeTitle ?? activeProgram?.seriesName, subtitle != activeProgram?.name {
                        detailText += " • \(subtitle)"
                    }
                    
                    let item = CPListItem(text: channelText, detailText: detailText)
                    item.setImage(UIImage(systemName: "tv"))
                    item.playingIndicatorLocation = .trailing
                    item.playbackConfiguration = CPPlaybackConfiguration(
                        preferredPresentation: .video,
                        playbackAction: .play,
                        elapsedTime: .zero,
                        duration: .zero
                    )
                    
                    // FIX #3: Strictly use the Channel Logo (channel.id), matching ChannelImageView
                    Task {
                        let urlString = "\(cleanBaseURL)/Items/\(channel.id)/Images/Primary?maxWidth=200&api_key=\(accessToken)"
                        if let url = URL(string: urlString),
                           let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url)),
                           let rawImage = UIImage(data: data) {
                            let formatted = self.formatCarPlayIcon(rawImage)
                            await MainActor.run { item.setImage(formatted) }
                        }
                    }
                    
                    item.handler = { [weak self] selectedItem, completion in
                        self?.handleChannelSelection(
                            listItem: selectedItem as? CPListItem,
                            channel: channel,
                            program: activeProgram,
                            completion: completion
                        )
                    }
                    return item
                }
                
                let startNum = chunk.first?.number ?? "\(index * chunkSize + 1)"
                let endNum = chunk.last?.number ?? "\(index * chunkSize + chunk.count)"
                let sectionTitle = "Channels \(startNum) - \(endNum)"
                
                builtSections.append(CPListSection(items: listItems, header: sectionTitle, sectionIndexTitle: "\(index + 1)"))
            }
            
            template.updateSections(builtSections)
            
        } catch {
            print("CarPlay: Failed to fetch channels/programs - \(error)")
            let errorItem = CPListItem(text: "Failed to load channels", detailText: error.localizedDescription)
            template.updateSections([CPListSection(items: [errorItem])])
        }
    }
    
    private func handleChannelSelection(
        listItem: CPListItem?,
        channel: LiveTvChannelDto,
        program: BaseItemDto?,
        completion: @escaping () -> Void
    ) {
        Task {
            // Resolve stream URL and configure AVPlayer for CarPlay video/audio streaming
            let resolvedStream = await JFOpenLiveStreamService.resolveStreamURLWithSession(
                channelId: channel.id,
                userId: appState.userID,
                serverURL: appState.serverURL,
                accessToken: appState.accessToken,
                deviceId: appState.deviceId,
                debug: true
            )
            
            guard let finalUrlStr = resolvedStream.url, let finalUrl = URL(string: finalUrlStr) else {
                await MainActor.run {
                    completion()
                    let errorAlert = CPAlertTemplate(titleVariants: ["Playback Failed"], actions: [])
                    self.interfaceController?.presentTemplate(errorAlert, animated: true, completion: nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        self.interfaceController?.dismissTemplate(animated: true, completion: nil)
                    }
                }
                return
            }
            
            await MainActor.run {
                self.configureAudioSession()
                
                let asset = AVURLAsset(url: finalUrl)
                let playerItem = AVPlayerItem(asset: asset)
                
                // Video/CarPlay stream reliability flags
                playerItem.preferredForwardBufferDuration = 5.0
                playerItem.canUseNetworkResourcesForLiveStreamingWhilePaused = true
                
                self.player?.pause()
                let newPlayer = AVPlayer(playerItem: playerItem)
                newPlayer.allowsExternalPlayback = true
                newPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
                newPlayer.automaticallyWaitsToMinimizeStalling = true
                self.player = newPlayer
                newPlayer.play()
                
                self.activeListItem?.isPlaying = false
                listItem?.isPlaying = true
                self.activeListItem = listItem
                
                self.currentPlayingChannel = channel
                self.currentPlayingProgram = program
                
                self.startMetadataTimer()
            }
            
            await self.updateNowPlayingInfo(channel: channel, program: program)
            
            await MainActor.run {
                // Calling completion() triggers CPPlaybackConfiguration(.video) to present
                // CarPlay's system video player (or CPNowPlayingTemplate fallback).
                completion()
            }
        }
    }
    
    // MARK: - Metadata Refresh Loop
    
    private func startMetadataTimer() {
        metadataTask?.cancel()
        metadataTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if Task.isCancelled { break }
                await self?.refreshMetadata()
            }
        }
    }
    
    private func refreshMetadata() async {
        guard let channel = currentPlayingChannel else { return }
        let serverURL = appState.serverURL
        let userId = appState.userID
        let cleanBaseURL = serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL
        
        let now = Date()
        let end = now.addingTimeInterval(3600)
        let iso = ISO8601DateFormatter()
        iso.timeZone = TimeZone(secondsFromGMT: 0)
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        
        let channelId = channel.id
        guard let programsUrl = URL(string: "\(cleanBaseURL)/LiveTv/Programs?userId=\(userId)&channelIds=\(channelId)&startDate=\(iso.string(from: now))&endDate=\(iso.string(from: end))&EnableTotalRecordCount=false") else { return }
        
        var programsReq = URLRequest(url: programsUrl)
        programsReq.setValue(appState.getAuthorizationHeader(includeToken: true), forHTTPHeaderField: "Authorization")
        
        do {
            let (programsData, _) = try await URLSession.shared.data(for: programsReq)
            let decoder = createJellyfinDecoder()
            let programsResponse = try decoder.decode(ProgramsResponse.self, from: programsData)
            
            var activeProgram: BaseItemDto? = nil
            if let programs = programsResponse.items {
                for prog in programs {
                    if let start = prog.startDate, let end = prog.endDate {
                        if start <= now && now <= end {
                            activeProgram = prog
                            break
                        }
                    }
                }
            }
            
            if activeProgram?.id != self.currentPlayingProgram?.id {
                self.currentPlayingProgram = activeProgram
                await self.updateNowPlayingInfo(channel: channel, program: activeProgram)
            }
        } catch {
            print("CarPlay: Failed to refresh program metadata - \(error)")
        }
    }
    
    private func updateNowPlayingInfo(channel: LiveTvChannelDto, program: BaseItemDto?) async {
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        
        nowPlayingInfo[MPMediaItemPropertyTitle] = program?.name ?? channel.name
        nowPlayingInfo[MPMediaItemPropertyArtist] = channel.name
        
        if let subtitle = program?.episodeTitle ?? program?.seriesName, subtitle != program?.name {
            nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = subtitle
        } else if let overview = program?.overview {
            nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = overview
        } else {
            nowPlayingInfo.removeValue(forKey: MPMediaItemPropertyAlbumTitle)
        }
        
        nowPlayingInfo[MPNowPlayingInfoPropertyIsLiveStream] = true
        
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        
        // Artwork for Now Playing screen: use channel logo or active program banner
        let imageId = channel.id
        let cleanBaseURL = self.appState.serverURL.hasSuffix("/") ? String(self.appState.serverURL.dropLast()) : self.appState.serverURL
        
        let urlString = "\(cleanBaseURL)/Items/\(imageId)/Images/Primary?maxWidth=600&api_key=\(self.appState.accessToken)"
        
        if let url = URL(string: urlString),
           let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url)),
           let image = UIImage(data: data) {
            await MainActor.run {
                var updatedInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
                let artwork = MPMediaItemArtwork(boundsSize: image.size, requestHandler: { _ in return image })
                updatedInfo[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = updatedInfo
            }
        }
    }
}
