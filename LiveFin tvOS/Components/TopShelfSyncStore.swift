//
//  TopShelfSyncStore.swift
//  LiveFin tvOS
//

#if os(tvOS)
import Foundation
import TVServices

/// Shared data model persisted in the App Group container so the Top Shelf
/// extension can display cached On Now programs if the server is briefly unreachable.
struct TopShelfCachedProgram: Codable, Equatable {
    let id: String
    let name: String
    let episodeTitle: String?
    let seriesName: String?
    let seriesId: String?
    let channelId: String?
    let channelName: String?
    let startDate: Date?
    let endDate: Date?
    let primaryImageAspectRatio: Double?
}

/// Deep-link routes opened by `TVTopShelfAction` URLs (`livefin://topshelf/...`).
enum TopShelfDeepLink: Equatable {
    case playChannel(channelId: String, channelName: String?, programId: String?)
    case openProgram(programId: String, channelId: String?, channelName: String?, programName: String?)

    init?(url: URL) {
        guard url.scheme?.lowercased() == "livefin",
              url.host?.lowercased() == "topshelf" else {
            return nil
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []
        func value(for name: String) -> String? {
            guard let raw = queryItems.first(where: { $0.name == name })?.value, !raw.isEmpty else {
                return nil
            }
            return raw
        }

        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        switch path {
        case "play":
            guard let channelId = value(for: "channelId") else { return nil }
            self = .playChannel(
                channelId: channelId,
                channelName: value(for: "channelName"),
                programId: value(for: "programId")
            )
        case "program":
            guard let programId = value(for: "programId") else { return nil }
            self = .openProgram(
                programId: programId,
                channelId: value(for: "channelId"),
                channelName: value(for: "channelName"),
                programName: value(for: "programName")
            )
        default:
            return nil
        }
    }
}

/// Synchronizes Jellyfin credentials and On Now program snapshots from the main tvOS app
/// into the shared App Group container read by the TV Top Shelf Extension.
enum TopShelfSyncStore {
    static let appGroupIdentifier = "group.com.kpgamingz.LiveFin"

    private enum Keys {
        static let isLoggedIn = "topshelf.isLoggedIn"
        static let isDemoMode = "topshelf.isDemoMode"
        static let serverURL = "topshelf.serverURL"
        static let accessToken = "topshelf.accessToken"
        static let userID = "topshelf.userID"
        static let deviceId = "topshelf.deviceId"
        static let clientVersion = "topshelf.clientVersion"
        static let clientDevice = "topshelf.clientDevice"
        static let cachedPrograms = "topshelf.cachedOnNowPrograms"
        static let lastProgramSignature = "topshelf.lastProgramSignature"
    }

    private static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }

    static func syncSession(
        serverURL: String,
        accessToken: String,
        userID: String,
        isLoggedIn: Bool,
        isDemoMode: Bool,
        deviceId: String,
        clientVersion: String,
        clientDevice: String
    ) {
        guard let defaults = sharedDefaults else { return }

        let previousServer = defaults.string(forKey: Keys.serverURL) ?? ""
        let previousToken = defaults.string(forKey: Keys.accessToken) ?? ""
        let previousUser = defaults.string(forKey: Keys.userID) ?? ""
        let previousLoggedIn = defaults.bool(forKey: Keys.isLoggedIn)
        let previousDemo = defaults.bool(forKey: Keys.isDemoMode)

        defaults.set(isLoggedIn, forKey: Keys.isLoggedIn)
        defaults.set(isDemoMode, forKey: Keys.isDemoMode)
        defaults.set(serverURL, forKey: Keys.serverURL)
        defaults.set(accessToken, forKey: Keys.accessToken)
        defaults.set(userID, forKey: Keys.userID)
        defaults.set(deviceId, forKey: Keys.deviceId)
        defaults.set(clientVersion, forKey: Keys.clientVersion)
        defaults.set(clientDevice, forKey: Keys.clientDevice)

        let didChange = previousServer != serverURL
            || previousToken != accessToken
            || previousUser != userID
            || previousLoggedIn != isLoggedIn
            || previousDemo != isDemoMode

        if didChange {
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }

    static func clearSession() {
        guard let defaults = sharedDefaults else { return }
        defaults.set(false, forKey: Keys.isLoggedIn)
        defaults.set(false, forKey: Keys.isDemoMode)
        defaults.removeObject(forKey: Keys.serverURL)
        defaults.removeObject(forKey: Keys.accessToken)
        defaults.removeObject(forKey: Keys.userID)
        defaults.removeObject(forKey: Keys.cachedPrograms)
        defaults.removeObject(forKey: Keys.lastProgramSignature)
        TVTopShelfContentProvider.topShelfContentDidChange()
    }

    static func syncOnNowPrograms(_ programs: [JFProgram], channels: [JFChannel]) {
        guard let defaults = sharedDefaults else { return }

        var channelLookup: [String: String] = [:]
        for channel in channels {
            channelLookup[channel.id] = channel.name
        }

        let snapshots: [TopShelfCachedProgram] = programs.prefix(20).map { program in
            let resolvedChannelName: String? = {
                if let explicit = program.channelName, !explicit.isEmpty {
                    return explicit
                }
                if let cid = program.channelId {
                    return channelLookup[cid]
                }
                return nil
            }()

            return TopShelfCachedProgram(
                id: program.id,
                name: program.name,
                episodeTitle: program.episodeTitle,
                seriesName: program.seriesName,
                seriesId: program.seriesId,
                channelId: program.channelId,
                channelName: resolvedChannelName,
                startDate: program.startDate,
                endDate: program.endDate,
                primaryImageAspectRatio: program.primaryImageAspectRatio
            )
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshots) {
            defaults.set(data, forKey: Keys.cachedPrograms)
        }

        let signature = snapshots
            .map { "\($0.id)|\($0.channelId ?? "")|\(Int($0.startDate?.timeIntervalSince1970 ?? 0))" }
            .joined(separator: ",")
        let previousSignature = defaults.string(forKey: Keys.lastProgramSignature) ?? ""
        if signature != previousSignature {
            defaults.set(signature, forKey: Keys.lastProgramSignature)
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }
}
#endif
