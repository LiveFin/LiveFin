//
//  PlaybackInfoService.swift
//  LiveFin
//
//  Created by KPGamingz on 5/17/25.
//

import Foundation
import JellyfinAPI
import UIKit
import VideoToolbox

struct JFPlaybackInfoService {
    public static var isAV1HardwareSupported: Bool = {
        if #available(iOS 17.0, tvOS 17.0, macOS 14.0, *) {
            return VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
        }
        return false
    }()
    static func fetchPlaybackInfo(appState: AppState, itemId: String, debug: Bool = false, isLiveTV: Bool = false) async throws -> PlaybackInfoResponse {
        try await fetchPlaybackInfo(
            itemId: itemId,
            userId: appState.userID,
            serverURL: appState.serverURL,
            accessToken: appState.accessToken,
            deviceId: appState.deviceId,
            deviceName: appState.clientDevice,
            clientVersion: appState.clientVersion,
            maxBitrate: appState.streamingQuality.maxBitrate,
            debug: debug,
            isLiveTV: isLiveTV
        )
    }

    static func fetchPlaybackInfoWithTranscodingUrl(appState: AppState, itemId: String, debug: Bool = false, isLiveTV: Bool = false) async throws -> (PlaybackInfoResponse, String?, String?, String?) {
        try await fetchPlaybackInfoWithTranscodingUrl(
            itemId: itemId,
            userId: appState.userID,
            serverURL: appState.serverURL,
            accessToken: appState.accessToken,
            deviceId: appState.deviceId,
            deviceName: appState.clientDevice,
            clientVersion: appState.clientVersion,
            maxBitrate: appState.streamingQuality.maxBitrate,
            debug: debug,
            isLiveTV: isLiveTV
        )
    }

    static func buildDeviceProfile(maxBitrate: Int? = nil, isLiveTV: Bool = false) -> [String: Any] {
        var profile: [String: Any] = [:]

        // tvOS (Apple TV) is almost always wired/strong Wi-Fi and HDMI-connected to an
        // AVR/soundbar, so it can pass through multichannel bitstream audio that a phone
        // or iPad never will. iOS is capped more conservatively for AirPlay/Bluetooth/
        // built-in-speaker playback.
        #if os(tvOS)
        let profileName = "LiveFin tvOS"
        let defaultBitrate = 200_000_000
        let directPlayAudioCodecs = "aac,ac3,eac3,truehd,dts,dca,mp3,alac,flac"
        let hlsAudioCodecs = "aac,ac3,eac3,truehd,dts,dca,mp3,flac"
        let transcodeAudioCodecs = "aac,ac3,eac3,truehd,dts,dca,mp3,alac,flac"
        let maxAudioChannels = "8"
        #else
        let profileName = "LiveFin iOS"
        let defaultBitrate = 140_000_000
        let directPlayAudioCodecs = "aac,ac3,eac3,mp3,alac,flac"
        let hlsAudioCodecs = "aac,ac3,eac3,mp3,flac"
        let transcodeAudioCodecs = "aac,ac3,mp3,alac,flac,eac3"
        let maxAudioChannels = "6"
        #endif

        profile["Name"] = profileName
        profile["MaxStreamingBitrate"] = maxBitrate ?? defaultBitrate

        // AVPlayer on iOS 26+ natively supports H.264, HEVC (8-bit and 10-bit), and conditionally AV1
        // (strictly on devices with hardware decode support such as A17 Pro / M3+) in MP4/M4V/MOV containers.
        // HLS (m3u8) on Apple platforms does NOT support AV1; HLS streams must use H.264 or HEVC.
        // Codecs like MPEG2, VC-1, VP9, and VP9 10-bit cannot be played natively by AVPlayer
        // and are excluded from DirectPlayProfiles so Jellyfin will transcode them.
        var directVideoCodecs = "h264,hevc,h265"
        if isAV1HardwareSupported {
            directVideoCodecs += ",av1"
        }

        profile["DirectPlayProfiles"] = [[
            "Container": "mp4,m4v,mov",
            "Type": "Video",
            "AudioCodec": directPlayAudioCodecs,
            "VideoCodec": directVideoCodecs
        ], [
            "Container": "m3u8",
            "Type": "Video",
            "AudioCodec": hlsAudioCodecs,
            "VideoCodec": "h264,hevc,h265"
        ], [
            "Container": "aac,mp3,alac,flac,m4a,m4b,wav",
            "Type": "Audio"
        ]]

        var transcodingProfiles: [[String: Any]] = []
        
        let mp4TranscodeProfile: [String: Any] = [
            "Container": "mp4",
            "Type": "Video",
            "AudioCodec": transcodeAudioCodecs,
            "VideoCodec": "hevc,h265,h264",
            "Protocol": "hls",
            "Context": "Streaming",
            "MaxAudioChannels": maxAudioChannels,
            "MinSegments": 2
        ]
        
        let tsTranscodeProfile: [String: Any] = [
            "Container": "ts",
            "Type": "Video",
            "AudioCodec": "aac,ac3,eac3",
            "VideoCodec": "h264",
            "Protocol": "hls",
            "Context": "Streaming",
            "MaxAudioChannels": maxAudioChannels,
            "MinSegments": 2
        ]
        
        // ts is offered as a transcode target for both Live TV and library (VOD) content,
        // on both platforms — prioritized for Live TV for tuner stability, deprioritized behind
        // mp4 for library since most servers/clients handle fMP4-in-HLS more predictably for on-demand seeking.
        if isLiveTV {
            transcodingProfiles.append(tsTranscodeProfile)
            transcodingProfiles.append(mp4TranscodeProfile)
        } else {
            transcodingProfiles.append(mp4TranscodeProfile)
            transcodingProfiles.append(tsTranscodeProfile)
        }
        
        transcodingProfiles.append(contentsOf: [[
            "Container": "mp3", "Type": "Audio", "AudioCodec": "mp3", "Protocol": "http", "Context": "Streaming", "MaxAudioChannels": "2"
        ], [
            "Container": "aac", "Type": "Audio", "AudioCodec": "aac", "Protocol": "http", "Context": "Streaming", "MaxAudioChannels": "2"
        ]])
        
        profile["TranscodingProfiles"] = transcodingProfiles

        // Restored "External" delivery method so Direct Play doesn't force a heavy burn-in transcode
        profile["SubtitleProfiles"] = [[
            "Format": "srt", "Method": "External"
        ], [
            "Format": "subrip", "Method": "External"
        ], [
            "Format": "srt", "Method": "Hls"
        ], [
            "Format": "subrip", "Method": "Hls"
        ], [
            "Format": "vtt", "Method": "External"
        ],[
            "Format": "vtt", "Method": "Hls"
        ], [
            "Format": "ass", "Method": "External"
        ], [
            "Format": "ssa", "Method": "External"
        ]]

        // Progressive playback requirement: AVPlayer cannot deinterlace hardware feeds.
        let interlacedRule: [String: Any] = [
            "Condition": "Equals",
            "Property": "IsInterlaced",
            "Value": "false"
        ]

        // H.264 Conditions: Level <= 5.2, 8-bit depth (Hi10P / 10-bit H.264 requires transcoding), progressive only.
        let h264Conditions: [[String: Any]] = [
            [ "Condition": "LessThanEqual", "Property": "VideoLevel", "Value": "52" ],
            [ "Condition": "LessThanEqual", "Property": "VideoBitDepth", "Value": "8" ],
            interlacedRule
        ]
        
        // HEVC Conditions: Level <= 6.1 (183), up to 10-bit depth (Main, Main 10, HDR10, HLG, Dolby Vision), progressive only.
        let hevcConditions: [[String: Any]] = [
            [ "Condition": "LessThanEqual", "Property": "VideoLevel", "Value": "183" ],
            [ "Condition": "LessThanEqual", "Property": "VideoBitDepth", "Value": "10", "IsRequired": false ],
            [ "Condition": "EqualsAny", "Property": "VideoRangeType", "Value": "SDR,HDR10,HLG,DOVI", "IsRequired": false ],
            [ "Condition": "EqualsAny", "Property": "VideoProfile", "Value": "Main,Main 10,Main10", "IsRequired": false ],
            interlacedRule
        ]

        var codecProfiles: [[String: Any]] = [[
            "Type": "Video", "Codec": "h264", "Conditions": h264Conditions
        ], [
            "Type": "Video", "Codec": "hevc,h265", "Conditions": hevcConditions
        ]]

        if isAV1HardwareSupported {
            // AV1 Conditions: Main profile, up to 10-bit depth (supported on A17 Pro / M3+), progressive only.
            let av1Conditions: [[String: Any]] = [
                [ "Condition": "LessThanEqual", "Property": "VideoBitDepth", "Value": "10", "IsRequired": false ],
                [ "Condition": "EqualsAny", "Property": "VideoProfile", "Value": "Main", "IsRequired": false ],
                [ "Condition": "EqualsAny", "Property": "VideoRangeType", "Value": "SDR,HDR10,HLG", "IsRequired": false ],
                interlacedRule
            ]
            codecProfiles.append([
                "Type": "Video", "Codec": "av1", "Conditions": av1Conditions
            ])
        }

        codecProfiles.append([
            "Type": "Audio", "Codec": "aac", "Conditions": [[
                "Condition": "LessThanEqual", "Property": "AudioChannels", "Value": maxAudioChannels
            ]]
        ])

        profile["CodecProfiles"] = codecProfiles
        
        return profile
    }

    static func fetchPlaybackInfo(
        itemId: String,
        userId: String,
        serverURL: String,
        accessToken: String,
        deviceId: String,
        deviceName: String? = nil,
        clientVersion: String = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0",
        maxBitrate: Int? = nil,
        enableDirectPlay: Bool = false,
        enableDirectStream: Bool = false,
        enableTranscoding: Bool = true,
        requireAvc: Bool? = nil,
        audioCodec: String? = nil,
        videoCodec: String? = nil,
        subtitleStreamIndex: Int? = nil,
        transcodingProtocol: String? = nil,
        transcodingContainer: String? = nil,
        allowVideoStreamCopy: Bool? = nil,
        allowAudioStreamCopy: Bool? = nil,
        mediaSourceId: String? = nil,
        transcodingUrl: String? = nil,
        debug: Bool = false,
        isLiveTV: Bool = false
    ) async throws -> PlaybackInfoResponse {
        let deviceInfo = await MainActor.run {
            return (name: UIDevice.current.name, model: UIDevice.current.model, system: UIDevice.current.systemName, version: UIDevice.current.systemVersion)
        }
        let resolvedDeviceName = deviceName ?? deviceInfo.name
        let base = serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL
        let url = URL(string: "\(base)/Items/\(itemId)/PlaybackInfo")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        // Modern Authorization Header for Jellyfin v12+
        let modernAuthHeader = "MediaBrowser Client=\"LiveFin\", Device=\"\(resolvedDeviceName)\", DeviceId=\"\(deviceId)\", Version=\"\(clientVersion)\", Token=\"\(accessToken)\""
        request.setValue(modernAuthHeader, forHTTPHeaderField: "Authorization")
        
        let userAgent = "LiveFin/\(clientVersion) (\(deviceInfo.model); \(deviceInfo.system) \(deviceInfo.version))"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        
        var body: [String: Any] = [
            "UserId": userId,
            "MaxStreamingBitrate": maxBitrate ?? 140_000_000,
            "AutoOpenLiveStream": true,
            "EnableDirectPlay": enableDirectPlay,
            "EnableDirectStream": enableDirectStream,
            "EnableTranscoding": enableTranscoding,
            "EnableAdaptiveBitrateStreaming": false,
            "RequireAvc": requireAvc ?? false
        ]
        
        if let subIndex = subtitleStreamIndex {
            body["SubtitleStreamIndex"] = subIndex
        }
        
        body["AudioCodec"] = audioCodec ?? "aac,ac3,eac3,mp3,alac,flac"
        body["VideoCodec"] = videoCodec ?? "hevc,h265,h264"
        body["TranscodingProtocol"] = transcodingProtocol ?? "hls"
        body["TranscodingContainer"] = transcodingContainer ?? (isLiveTV ? "ts" : "mp4")
        
        body["AllowVideoStreamCopy"] = allowVideoStreamCopy ?? false
        body["AllowAudioStreamCopy"] = allowAudioStreamCopy ?? true
        
        if let ms = mediaSourceId { body["MediaSourceId"] = ms }
        if enableTranscoding {
            body["DeviceProfile"] = buildDeviceProfile(maxBitrate: maxBitrate ?? 140_000_000, isLiveTV: isLiveTV)
        }
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(PlaybackInfoResponse.self, from: data)
    }

    static func fetchPlaybackInfoWithTranscodingUrl(
        itemId: String,
        userId: String,
        serverURL: String,
        accessToken: String,
        deviceId: String,
        deviceName: String? = nil,
        clientVersion: String = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0",
        maxBitrate: Int? = nil,
        enableDirectPlay: Bool = false,
        enableDirectStream: Bool = false,
        enableTranscoding: Bool = true,
        requireAvc: Bool? = nil,
        audioCodec: String? = nil,
        videoCodec: String? = nil,
        subtitleStreamIndex: Int? = nil,
        transcodingProtocol: String? = nil,
        transcodingContainer: String? = nil,
        allowVideoStreamCopy: Bool? = nil,
        allowAudioStreamCopy: Bool? = nil,
        mediaSourceId: String? = nil,
        transcodingUrl: String? = nil,
        debug: Bool = false,
        isLiveTV: Bool = false
    ) async throws -> (PlaybackInfoResponse, String?, String?, String?) {
        let deviceInfo = await MainActor.run {
            return (name: UIDevice.current.name, model: UIDevice.current.model, system: UIDevice.current.systemName, version: UIDevice.current.systemVersion)
        }
        let resolvedDeviceName = deviceName ?? deviceInfo.name
        let base = serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL
        let url = URL(string: "\(base)/Items/\(itemId)/PlaybackInfo")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        // Modern Authorization Header for Jellyfin v12+
        let modernAuthHeader = "MediaBrowser Client=\"LiveFin\", Device=\"\(resolvedDeviceName)\", DeviceId=\"\(deviceId)\", Version=\"\(clientVersion)\", Token=\"\(accessToken)\""
        request.setValue(modernAuthHeader, forHTTPHeaderField: "Authorization")
        
        let userAgent = "LiveFin/\(clientVersion) (\(deviceInfo.model); \(deviceInfo.system) \(deviceInfo.version))"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        
        var body: [String: Any] = [
            "UserId": userId,
            "MaxStreamingBitrate": maxBitrate ?? 140_000_000,
            "AutoOpenLiveStream": true,
            "EnableDirectPlay": enableDirectPlay,
            "EnableDirectStream": enableDirectStream,
            "EnableTranscoding": enableTranscoding,
            "EnableAdaptiveBitrateStreaming": false,
            "RequireAvc": requireAvc ?? false
        ]
        
        if let subIndex = subtitleStreamIndex {
            body["SubtitleStreamIndex"] = subIndex
        }
        
        body["AudioCodec"] = audioCodec ?? "aac,ac3,eac3,mp3,alac,flac"
        body["VideoCodec"] = videoCodec ?? "hevc,h265,h264"
        body["TranscodingProtocol"] = transcodingProtocol ?? "hls"
        body["TranscodingContainer"] = transcodingContainer ?? (isLiveTV ? "ts" : "mp4")
        
        body["AllowVideoStreamCopy"] = allowVideoStreamCopy ?? true
        body["AllowAudioStreamCopy"] = allowAudioStreamCopy ?? true
        
        if let ms = mediaSourceId { body["MediaSourceId"] = ms }
        if enableTranscoding {
            body["DeviceProfile"] = buildDeviceProfile(maxBitrate: maxBitrate ?? 140_000_000, isLiveTV: isLiveTV)
        }
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        
        let playback = try JSONDecoder().decode(PlaybackInfoResponse.self, from: data)
        var outTranscodingUrl: String? = nil
        var mediaSourceIdOut: String? = nil
        var playSessionId: String? = nil
        
        if let jsonRoot = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let rootTranscodeRaw: String? = (
                (jsonRoot["TranscodingUrl"] as? String) ??
                (jsonRoot["TranscodingURL"] as? String) ??
                (jsonRoot["transcodingUrl"] as? String)
            )?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rootIsHls = rootTranscodeRaw?.lowercased().contains(".m3u8") == true
            
            if let msArr = (jsonRoot["MediaSources"] as? [[String: Any]]) ?? (jsonRoot["mediaSources"] as? [[String: Any]]) {
                var hlsWithTranscode: (url: String, id: String?)? = nil
                var tsWithTranscode: (url: String, id: String?)? = nil
                var firstWithTranscode: (url: String, id: String?)? = nil
                
                for ms in msArr {
                    let turlRaw = ((ms["TranscodingUrl"] as? String) ?? (ms["TranscodingURL"] as? String) ?? (ms["transcodingUrl"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let mid = (ms["Id"] as? String) ?? (ms["id"] as? String)
                    let container = (ms["Container"] as? String) ?? (ms["container"] as? String)
                    
                    guard let turl = turlRaw, !turl.isEmpty else { continue }
                    if firstWithTranscode == nil { firstWithTranscode = (turl, mid) }
                    if turl.lowercased().contains(".m3u8") { hlsWithTranscode = (turl, mid) }
                    if (container?.lowercased() == "ts") { tsWithTranscode = (turl, mid) }
                }
                
                if let chosen = hlsWithTranscode {
                    outTranscodingUrl = chosen.url
                    mediaSourceIdOut = chosen.id
                } else if let chosen = tsWithTranscode {
                    outTranscodingUrl = chosen.url
                    mediaSourceIdOut = chosen.id
                } else if let root = rootTranscodeRaw, !root.isEmpty, rootIsHls {
                    outTranscodingUrl = root
                } else if let chosen = firstWithTranscode {
                    outTranscodingUrl = chosen.url
                    mediaSourceIdOut = chosen.id
                } else if let root = rootTranscodeRaw, !root.isEmpty {
                    outTranscodingUrl = root
                } else {
                    if let first = msArr.first { mediaSourceIdOut = (first["Id"] as? String) ?? (first["id"] as? String) }
                }
            } else {
                if let root = rootTranscodeRaw, !root.isEmpty { outTranscodingUrl = root }
            }
            playSessionId = (jsonRoot["PlaySessionId"] as? String) ?? (jsonRoot["playSessionId"] as? String)
        }
        return (playback, outTranscodingUrl, mediaSourceIdOut, playSessionId)
    }
}
