//
//  ContentProvider.swift
//  LiveFin Top Shelf
//

import Foundation
import TVServices
import UIKit

final class ContentProvider: TVTopShelfContentProvider {

    private static let appGroupIdentifier = "group.com.kpgamingz.LiveFin"
    private static let maxTopShelfPrograms = 20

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
    }

    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        return URLSession(configuration: config)
    }()

    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        guard let defaults = UserDefaults(suiteName: Self.appGroupIdentifier),
              defaults.bool(forKey: Keys.isLoggedIn) else {
            return nil
        }

        pruneExpiredImageCache()

        if defaults.bool(forKey: Keys.isDemoMode) {
            return await buildDemoTopShelfContent()
        }

        let serverURL = (defaults.string(forKey: Keys.serverURL) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let accessToken = defaults.string(forKey: Keys.accessToken) ?? ""
        let userID = defaults.string(forKey: Keys.userID) ?? ""
        let deviceId = defaults.string(forKey: Keys.deviceId) ?? "LiveFin-tvOS-TopShelf"
        let clientVersion = defaults.string(forKey: Keys.clientVersion) ?? "3.0"
        let clientDevice = defaults.string(forKey: Keys.clientDevice) ?? "Apple TV"

        guard !serverURL.isEmpty, !accessToken.isEmpty else {
            return nil
        }

        let session = TopShelfSession(
            baseURL: serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL,
            accessToken: accessToken,
            userID: userID,
            deviceId: deviceId,
            clientVersion: clientVersion,
            clientDevice: clientDevice
        )

        let now = Date()
        var programs = await fetchLiveOnNowPrograms(session: session, now: now)
        if programs.isEmpty {
            programs = loadCachedOnNowPrograms(from: defaults, now: now)
        }

        guard !programs.isEmpty else {
            return nil
        }

        let targetPrograms = Array(programs.prefix(Self.maxTopShelfPrograms))
        let shelfItems = await buildShelfItems(for: targetPrograms, session: session, now: now)
        guard !shelfItems.isEmpty else {
            return nil
        }

        let section = TVTopShelfItemCollection(items: shelfItems)
        section.title = "On Now"
        return TVTopShelfSectionedContent(sections: [section])
    }

    // MARK: - Live Jellyfin Fetching

    private func fetchLiveOnNowPrograms(session: TopShelfSession, now: Date) async -> [TopShelfProgram] {
        async let channelsTask = fetchChannelNames(session: session)
        async let programsTask = fetchAiringPrograms(session: session)

        let (channelNames, rawPrograms) = await (channelsTask, programsTask)
        guard let rawPrograms else { return [] }

        let active = rawPrograms
            .filter { $0.isActive(at: now) }
            .map { program -> TopShelfProgram in
                if let existing = program.channelName, !existing.isEmpty {
                    return program
                }
                if let cid = program.channelId, let resolved = channelNames[cid], !resolved.isEmpty {
                    return program.withChannelName(resolved)
                }
                return program
            }

        return active.sorted { lhs, rhs in
            let leftStart = lhs.startDate ?? .distantFuture
            let rightStart = rhs.startDate ?? .distantFuture
            if leftStart == rightStart {
                let leftChannel = lhs.channelName ?? ""
                let rightChannel = rhs.channelName ?? ""
                return leftChannel.localizedCaseInsensitiveCompare(rightChannel) == .orderedAscending
            }
            return leftStart < rightStart
        }
    }

    private func fetchChannelNames(session: TopShelfSession) async -> [String: String] {
        guard var components = URLComponents(string: "\(session.baseURL)/LiveTv/Channels") else {
            return [:]
        }
        var queryItems = [
            URLQueryItem(name: "Limit", value: "1000"),
            URLQueryItem(name: "StartIndex", value: "0")
        ]
        if !session.userID.isEmpty {
            queryItems.append(URLQueryItem(name: "userId", value: session.userID))
        }
        components.queryItems = queryItems
        guard let url = components.url else { return [:] }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(session.authorizationHeader, forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return [:]
            }
            var map: [String: String] = [:]
            if let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = root["Items"] as? [[String: Any]] {
                for item in items {
                    if let id = item["Id"] as? String, let name = item["Name"] as? String {
                        map[id] = name
                    }
                }
            } else if let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                for item in items {
                    if let id = item["Id"] as? String, let name = item["Name"] as? String {
                        map[id] = name
                    }
                }
            }
            return map
        } catch {
            return [:]
        }
    }

    private func fetchAiringPrograms(session: TopShelfSession) async -> [TopShelfProgram]? {
        guard var components = URLComponents(string: "\(session.baseURL)/LiveTv/Programs") else {
            return nil
        }
        var queryItems = [
            URLQueryItem(name: "IsAiring", value: "true"),
            URLQueryItem(name: "Limit", value: "50"),
            URLQueryItem(name: "EnableImageTypes", value: "Primary,Backdrop,Thumb"),
            URLQueryItem(
                name: "fields",
                value: "SeriesName,EpisodeTitle,RunTimeTicks,PrimaryImageAspectRatio,ImageTags,BackdropImageTags,ParentBackdropImageTags,SeriesId"
            )
        ]
        if !session.userID.isEmpty {
            queryItems.append(URLQueryItem(name: "userId", value: session.userID))
        }
        components.queryItems = queryItems
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(session.authorizationHeader, forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }
            if let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = root["Items"] as? [[String: Any]] {
                return items.compactMap { TopShelfProgram(json: $0) }
            }
            if let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                return items.compactMap { TopShelfProgram(json: $0) }
            }
            return []
        } catch {
            return nil
        }
    }

    private func loadCachedOnNowPrograms(from defaults: UserDefaults, now: Date) -> [TopShelfProgram] {
        guard let data = defaults.data(forKey: Keys.cachedPrograms) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let cached = try? decoder.decode([CachedProgramPayload].self, from: data) else {
            return []
        }
        return cached
            .map { payload in
                TopShelfProgram(
                    id: payload.id,
                    name: payload.name,
                    episodeTitle: payload.episodeTitle,
                    seriesName: payload.seriesName,
                    seriesId: payload.seriesId,
                    channelId: payload.channelId,
                    channelName: payload.channelName,
                    startDate: payload.startDate,
                    endDate: payload.endDate,
                    runTimeTicks: nil,
                    primaryImageAspectRatio: payload.primaryImageAspectRatio,
                    hasThumbImage: false,
                    hasBackdropImage: false,
                    hasPrimaryImage: true
                )
            }
            .filter { $0.isActive(at: now) }
    }

    // MARK: - Top Shelf Item Construction

    private func buildShelfItems(
        for programs: [TopShelfProgram],
        session: TopShelfSession,
        now: Date
    ) async -> [TVTopShelfSectionedItem] {
        let cardPointSize = resolvedHDTVCardSize()

        var indexedResults: [(Int, TVTopShelfSectionedItem)] = []
        await withTaskGroup(of: (Int, TVTopShelfSectionedItem)?.self) { group in
            for (index, program) in programs.enumerated() {
                group.addTask { [weak self] in
                    guard let self else { return nil }
                    let imageURL = await self.prepareCardImageURL(
                        for: program,
                        session: session,
                        pointSize: cardPointSize
                    )
                    let item = self.makeSectionedItem(for: program, imageURL: imageURL, now: now)
                    return (index, item)
                }
            }

            for await result in group {
                if let result {
                    indexedResults.append(result)
                }
            }
        }

        return indexedResults
            .sorted { $0.0 < $1.0 }
            .map { $0.1 }
    }

    private func makeSectionedItem(
        for program: TopShelfProgram,
        imageURL: URL?,
        now: Date
    ) -> TVTopShelfSectionedItem {
        let item = TVTopShelfSectionedItem(identifier: program.stableIdentifier)
        item.title = program.displayTitle
        item.imageShape = .hdtv

        if let imageURL {
            item.setImageURL(imageURL, for: .screenScale1x)
            item.setImageURL(imageURL, for: .screenScale2x)
        }

        if let progress = program.progress(at: now) {
            item.playbackProgress = progress
        }

        if let displayURL = makeProgramDeepLink(for: program) {
            item.displayAction = TVTopShelfAction(url: displayURL)
        }
        if let playURL = makePlayDeepLink(for: program) {
            item.playAction = TVTopShelfAction(url: playURL)
        } else if let displayURL = makeProgramDeepLink(for: program) {
            item.playAction = TVTopShelfAction(url: displayURL)
        }

        return item
    }

    private func makeProgramDeepLink(for program: TopShelfProgram) -> URL? {
        var components = URLComponents()
        components.scheme = "livefin"
        components.host = "topshelf"
        components.path = "/program"
        var items = [
            URLQueryItem(name: "programId", value: program.id),
            URLQueryItem(name: "programName", value: program.name)
        ]
        if let channelId = program.channelId, !channelId.isEmpty {
            items.append(URLQueryItem(name: "channelId", value: channelId))
        }
        if let channelName = program.channelName, !channelName.isEmpty {
            items.append(URLQueryItem(name: "channelName", value: channelName))
        }
        components.queryItems = items
        return components.url
    }

    private func makePlayDeepLink(for program: TopShelfProgram) -> URL? {
        guard let channelId = program.channelId, !channelId.isEmpty else {
            return nil
        }
        var components = URLComponents()
        components.scheme = "livefin"
        components.host = "topshelf"
        components.path = "/play"
        var items = [
            URLQueryItem(name: "channelId", value: channelId),
            URLQueryItem(name: "programId", value: program.id)
        ]
        if let channelName = program.channelName, !channelName.isEmpty {
            items.append(URLQueryItem(name: "channelName", value: channelName))
        }
        components.queryItems = items
        return components.url
    }

    // MARK: - Demo Mode Content

    private func buildDemoTopShelfContent() async -> (any TVTopShelfContent)? {
        let demoItems: [(id: String, title: String, channel: String, symbol: String)] = [
            ("1", "Live Headline News", "Demo News", "newspaper.fill"),
            ("2", "Championship Highlights", "Demo Sports", "sportscourt.fill"),
            ("3", "Adventure Time Hour", "Demo Kids", "sparkles.tv.fill"),
            ("4", "Cinema Feature Presentation", "Demo Movies", "film.fill"),
            ("5", "Live Concert Sessions", "Demo Music", "music.note.tv.fill")
        ]

        let pointSize = resolvedHDTVCardSize()
        var shelfItems: [TVTopShelfSectionedItem] = []

        for demo in demoItems {
            let program = TopShelfProgram(
                id: "demo-\(demo.id)",
                name: demo.title,
                episodeTitle: nil,
                seriesName: nil,
                seriesId: nil,
                channelId: demo.id,
                channelName: demo.channel,
                startDate: nil,
                endDate: nil,
                runTimeTicks: nil,
                primaryImageAspectRatio: 16.0 / 9.0,
                hasThumbImage: false,
                hasBackdropImage: false,
                hasPrimaryImage: false
            )

            let cacheKey = "demo_\(demo.id).jpg"
            let imageURL = cachedImageFileURL(for: cacheKey)
            if let imageURL, !FileManager.default.fileExists(atPath: imageURL.path) {
                let rendered = renderFallbackCard(
                    title: demo.title,
                    subtitle: demo.channel,
                    logo: nil,
                    symbolName: demo.symbol,
                    pointSize: pointSize
                )
                if let jpegData = rendered.jpegData(compressionQuality: 0.88) {
                    try? jpegData.write(to: imageURL, options: .atomic)
                }
            }

            let item = TVTopShelfSectionedItem(identifier: program.stableIdentifier)
            item.title = "\(demo.title) • \(demo.channel)"
            item.imageShape = .hdtv
            if let imageURL {
                item.setImageURL(imageURL, for: .screenScale1x)
                item.setImageURL(imageURL, for: .screenScale2x)
            }
            if let playURL = makePlayDeepLink(for: program) {
                let action = TVTopShelfAction(url: playURL)
                item.displayAction = action
                item.playAction = action
            }
            shelfItems.append(item)
        }

        guard !shelfItems.isEmpty else { return nil }
        let section = TVTopShelfItemCollection(items: shelfItems)
        section.title = "On Now"
        return TVTopShelfSectionedContent(sections: [section])
    }

    // MARK: - Artwork Downloading & 16:9 Compositing

    private func resolvedHDTVCardSize() -> CGSize {
        let reported = TVTopShelfSectionedContent.imageSize(for: .hdtv)
        if reported.width > 0 && reported.height > 0 {
            return reported
        }
        return CGSize(width: 448, height: 252)
    }

    private func prepareCardImageURL(
        for program: TopShelfProgram,
        session: TopShelfSession,
        pointSize: CGSize
    ) async -> URL? {
        let sanitizedId = sanitizeFilenameComponent(program.id)
        let sanitizedChannel = sanitizeFilenameComponent(program.channelId ?? "ch")
        let cacheFilename = "prog_\(sanitizedId)_\(sanitizedChannel).jpg"

        if let existingURL = cachedImageFileURL(for: cacheFilename),
           FileManager.default.fileExists(atPath: existingURL.path) {
            return existingURL
        }

        let fetched = await downloadBestArtwork(for: program, session: session)
        let composited: UIImage
        switch fetched {
        case .programArtwork(let image):
            composited = renderProgramArtworkCard(image: image, pointSize: pointSize)
        case .channelLogo(let logo):
            composited = renderFallbackCard(
                title: program.name,
                subtitle: program.channelName,
                logo: logo,
                symbolName: "tv.fill",
                pointSize: pointSize
            )
        case .none:
            composited = renderFallbackCard(
                title: program.name,
                subtitle: program.channelName,
                logo: nil,
                symbolName: "tv.fill",
                pointSize: pointSize
            )
        }

        if let targetURL = cachedImageFileURL(for: cacheFilename),
           let jpegData = composited.jpegData(compressionQuality: 0.85) {
            do {
                try jpegData.write(to: targetURL, options: .atomic)
                return targetURL
            } catch {
                // Fall through to remote HTTPS URL if disk write failed
            }
        }

        if session.baseURL.lowercased().hasPrefix("https://"),
           let fallbackHTTPS = URL(string: "\(session.baseURL)/Items/\(program.id)/Images/Primary?maxWidth=800&api_key=\(session.accessToken)") {
            return fallbackHTTPS
        }

        return nil
    }

    private enum ArtworkFetchResult {
        case programArtwork(UIImage)
        case channelLogo(UIImage)
        case none
    }

    private func downloadBestArtwork(
        for program: TopShelfProgram,
        session: TopShelfSession
    ) async -> ArtworkFetchResult {
        var programPaths: [String] = []
        if program.hasThumbImage {
            programPaths.append("/Items/\(program.id)/Images/Thumb?maxWidth=900")
        }
        if program.hasBackdropImage {
            programPaths.append("/Items/\(program.id)/Images/Backdrop?maxWidth=900")
        }
        programPaths.append("/Items/\(program.id)/Images/Primary?maxWidth=900")

        if let seriesId = program.seriesId, !seriesId.isEmpty {
            programPaths.append("/Items/\(seriesId)/Images/Thumb?maxWidth=900")
            programPaths.append("/Items/\(seriesId)/Images/Backdrop?maxWidth=900")
            programPaths.append("/Items/\(seriesId)/Images/Primary?maxWidth=700")
        }

        for path in programPaths {
            if let image = await fetchImage(path: path, session: session) {
                return .programArtwork(image)
            }
        }

        if let channelId = program.channelId, !channelId.isEmpty,
           let logo = await fetchImage(path: "/Items/\(channelId)/Images/Primary?maxWidth=500", session: session) {
            return .channelLogo(logo)
        }

        return .none
    }

    private func fetchImage(path: String, session: TopShelfSession) async -> UIImage? {
        guard let url = URL(string: session.baseURL + path) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(session.authorizationHeader, forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  !data.isEmpty,
                  let image = UIImage(data: data) else {
                return nil
            }
            return image
        } catch {
            return nil
        }
    }

    private func renderProgramArtworkCard(image: UIImage, pointSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: pointSize, format: format)
        return renderer.image { context in
            let cgContext = context.cgContext
            let canvasRect = CGRect(origin: .zero, size: pointSize)

            UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0).setFill()
            cgContext.fill(canvasRect)

            let imageSize = image.size
            guard imageSize.width > 0, imageSize.height > 0 else { return }
            let imageAspect = imageSize.width / imageSize.height

            if imageAspect >= 1.3 {
                let fillRect = aspectFillRect(for: imageSize, in: canvasRect)
                image.draw(in: fillRect)
            } else {
                // Portrait / square poster: draw darkened ambient backdrop + centered aspect-fit artwork
                let backdropRect = aspectFillRect(for: imageSize, in: canvasRect.insetBy(dx: -24, dy: -24))
                image.draw(in: backdropRect, blendMode: .normal, alpha: 0.45)

                UIColor(white: 0.04, alpha: 0.62).setFill()
                cgContext.fill(canvasRect)

                let fitRect = aspectFitRect(for: imageSize, in: canvasRect.insetBy(dx: 16, dy: 10))
                image.draw(in: fitRect)
            }
        }
    }

    private func renderFallbackCard(
        title: String,
        subtitle: String?,
        logo: UIImage?,
        symbolName: String,
        pointSize: CGSize
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: pointSize, format: format)
        return renderer.image { context in
            let cgContext = context.cgContext
            let canvasRect = CGRect(origin: .zero, size: pointSize)

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let colors = [
                UIColor(red: 0.11, green: 0.13, blue: 0.20, alpha: 1.0).cgColor,
                UIColor(red: 0.06, green: 0.07, blue: 0.11, alpha: 1.0).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
                cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: pointSize.width, y: pointSize.height),
                    options: []
                )
            } else {
                UIColor(red: 0.08, green: 0.09, blue: 0.13, alpha: 1.0).setFill()
                cgContext.fill(canvasRect)
            }

            let paddingX: CGFloat = 28
            if let logo, logo.size.width > 0, logo.size.height > 0 {
                let logoBox = CGRect(
                    x: paddingX,
                    y: 26,
                    width: pointSize.width - (paddingX * 2),
                    height: pointSize.height * 0.46
                )
                let fitRect = aspectFitRect(for: logo.size, in: logoBox)
                logo.draw(in: fitRect)
            } else {
                let config = UIImage.SymbolConfiguration(pointSize: 48, weight: .semibold)
                if let symbol = UIImage(systemName: symbolName, withConfiguration: config)?
                    .withTintColor(UIColor(white: 1.0, alpha: 0.85), renderingMode: .alwaysOriginal) {
                    let symbolOrigin = CGPoint(
                        x: (pointSize.width - symbol.size.width) * 0.5,
                        y: pointSize.height * 0.22
                    )
                    symbol.draw(at: symbolOrigin)
                }
            }

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byTruncatingTail

            let titleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraph
            ]
            let titleRect = CGRect(
                x: paddingX,
                y: pointSize.height * 0.58,
                width: pointSize.width - (paddingX * 2),
                height: 56
            )
            (title as NSString).draw(in: titleRect, withAttributes: titleAttributes)

            if let subtitle, !subtitle.isEmpty {
                let subtitleAttributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 16, weight: .semibold),
                    .foregroundColor: UIColor(white: 0.78, alpha: 1.0),
                    .paragraphStyle: paragraph
                ]
                let subtitleRect = CGRect(
                    x: paddingX,
                    y: pointSize.height - 40,
                    width: pointSize.width - (paddingX * 2),
                    height: 24
                )
                (subtitle as NSString).draw(in: subtitleRect, withAttributes: subtitleAttributes)
            }
        }
    }

    private func aspectFillRect(for sourceSize: CGSize, in targetRect: CGRect) -> CGRect {
        let scale = max(targetRect.width / sourceSize.width, targetRect.height / sourceSize.height)
        let width = sourceSize.width * scale
        let height = sourceSize.height * scale
        return CGRect(
            x: targetRect.midX - width * 0.5,
            y: targetRect.midY - height * 0.5,
            width: width,
            height: height
        )
    }

    private func aspectFitRect(for sourceSize: CGSize, in targetRect: CGRect) -> CGRect {
        let scale = min(targetRect.width / sourceSize.width, targetRect.height / sourceSize.height)
        let width = sourceSize.width * scale
        let height = sourceSize.height * scale
        return CGRect(
            x: targetRect.midX - width * 0.5,
            y: targetRect.midY - height * 0.5,
            width: width,
            height: height
        )
    }

    // MARK: - Image Cache Helpers

    private func imageCacheDirectory() -> URL? {
        let baseCachesDir: URL? = {
            if let groupRoot = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier) {
                return groupRoot.appendingPathComponent("Library/Caches", isDirectory: true)
            }
            return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        }()
        guard let cachesDir = baseCachesDir else {
            return nil
        }
        let dir = cachesDir.appendingPathComponent("TopShelfImages", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func cachedImageFileURL(for filename: String) -> URL? {
        imageCacheDirectory()?.appendingPathComponent(filename, isDirectory: false)
    }

    private func sanitizeFilenameComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let scalars = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let cleaned = String(scalars)
        return cleaned.isEmpty ? "item" : String(cleaned.prefix(48))
    }

    private func pruneExpiredImageCache() {
        guard let dir = imageCacheDirectory(),
              let files = try? FileManager.default.contentsOfDirectory(
                  at: dir,
                  includingPropertiesForKeys: [.contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return
        }
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        for fileURL in files {
            if let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]),
               let modified = values.contentModificationDate,
               modified < cutoff {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
    }
}

// MARK: - Internal Models

private struct TopShelfSession {
    let baseURL: String
    let accessToken: String
    let userID: String
    let deviceId: String
    let clientVersion: String
    let clientDevice: String

    var authorizationHeader: String {
        let parts = [
            "Token=\"\(accessToken)\"",
            "Client=\"LiveFin\"",
            "Device=\"\(clientDevice)\"",
            "DeviceId=\"\(deviceId)\"",
            "Version=\"\(clientVersion)\""
        ]
        return "MediaBrowser \(parts.joined(separator: ", "))"
    }
}

private struct CachedProgramPayload: Decodable {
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

private struct TopShelfProgram {
    let id: String
    let name: String
    let episodeTitle: String?
    let seriesName: String?
    let seriesId: String?
    let channelId: String?
    let channelName: String?
    let startDate: Date?
    let endDate: Date?
    let runTimeTicks: Int64?
    let primaryImageAspectRatio: Double?
    let hasThumbImage: Bool
    let hasBackdropImage: Bool
    let hasPrimaryImage: Bool

    var stableIdentifier: String {
        let startStamp = Int(startDate?.timeIntervalSince1970 ?? 0)
        return "\(channelId ?? "live")_\(id)_\(startStamp)"
    }

    var displayTitle: String {
        if let channelName, !channelName.isEmpty {
            return "\(name) • \(channelName)"
        }
        return name
    }

    func isActive(at date: Date) -> Bool {
        if let endDate {
            return endDate > date
        }
        if let startDate, let runTimeTicks {
            let duration = TimeInterval(Double(runTimeTicks) / 10_000_000.0)
            return startDate.addingTimeInterval(duration) > date
        }
        return true
    }

    func progress(at date: Date) -> Double? {
        guard let startDate else { return nil }
        let resolvedEnd: Date? = {
            if let endDate { return endDate }
            if let runTimeTicks {
                return startDate.addingTimeInterval(TimeInterval(Double(runTimeTicks) / 10_000_000.0))
            }
            return nil
        }()
        guard let resolvedEnd, startDate <= date, resolvedEnd > startDate else {
            return nil
        }
        let ratio = date.timeIntervalSince(startDate) / resolvedEnd.timeIntervalSince(startDate)
        return min(max(ratio, 0.0), 1.0)
    }

    func withChannelName(_ resolvedChannelName: String) -> TopShelfProgram {
        TopShelfProgram(
            id: id,
            name: name,
            episodeTitle: episodeTitle,
            seriesName: seriesName,
            seriesId: seriesId,
            channelId: channelId,
            channelName: resolvedChannelName,
            startDate: startDate,
            endDate: endDate,
            runTimeTicks: runTimeTicks,
            primaryImageAspectRatio: primaryImageAspectRatio,
            hasThumbImage: hasThumbImage,
            hasBackdropImage: hasBackdropImage,
            hasPrimaryImage: hasPrimaryImage
        )
    }

    init(
        id: String,
        name: String,
        episodeTitle: String?,
        seriesName: String?,
        seriesId: String?,
        channelId: String?,
        channelName: String?,
        startDate: Date?,
        endDate: Date?,
        runTimeTicks: Int64?,
        primaryImageAspectRatio: Double?,
        hasThumbImage: Bool,
        hasBackdropImage: Bool,
        hasPrimaryImage: Bool
    ) {
        self.id = id
        self.name = name
        self.episodeTitle = episodeTitle
        self.seriesName = seriesName
        self.seriesId = seriesId
        self.channelId = channelId
        self.channelName = channelName
        self.startDate = startDate
        self.endDate = endDate
        self.runTimeTicks = runTimeTicks
        self.primaryImageAspectRatio = primaryImageAspectRatio
        self.hasThumbImage = hasThumbImage
        self.hasBackdropImage = hasBackdropImage
        self.hasPrimaryImage = hasPrimaryImage
    }

    init?(json: [String: Any]) {
        guard let id = (json["Id"] as? String) ?? (json["ProgramId"] as? String) else {
            return nil
        }
        self.id = id
        self.name = (json["Name"] as? String) ?? "Live Program"
        self.episodeTitle = (json["EpisodeTitle"] as? String) ?? (json["Subtitle"] as? String)
        self.seriesName = json["SeriesName"] as? String
        self.seriesId = json["SeriesId"] as? String
        self.channelId = json["ChannelId"] as? String
        self.channelName = json["ChannelName"] as? String

        if let rawStart = (json["StartDate"] as? String) ?? (json["StartDateUtc"] as? String) {
            self.startDate = Self.parseISO8601(rawStart)
        } else {
            self.startDate = nil
        }

        if let rawEnd = (json["EndDate"] as? String) ?? (json["EndDateUtc"] as? String) {
            self.endDate = Self.parseISO8601(rawEnd)
        } else {
            self.endDate = nil
        }

        if let ticks = json["RunTimeTicks"] as? Int64 {
            self.runTimeTicks = ticks
        } else if let number = json["RunTimeTicks"] as? NSNumber {
            self.runTimeTicks = number.int64Value
        } else {
            self.runTimeTicks = nil
        }

        if let ratio = json["PrimaryImageAspectRatio"] as? Double {
            self.primaryImageAspectRatio = ratio
        } else if let number = json["PrimaryImageAspectRatio"] as? NSNumber {
            self.primaryImageAspectRatio = number.doubleValue
        } else {
            self.primaryImageAspectRatio = nil
        }

        let imageTags = json["ImageTags"] as? [String: Any]
        self.hasThumbImage = (imageTags?["Thumb"] as? String)?.isEmpty == false
        self.hasPrimaryImage = (imageTags?["Primary"] as? String)?.isEmpty == false

        let hasDirectBackdrop = (imageTags?["Backdrop"] as? String)?.isEmpty == false
        let backdropTags = (json["BackdropImageTags"] as? [String]) ?? []
        let parentBackdropTags = (json["ParentBackdropImageTags"] as? [String]) ?? []
        self.hasBackdropImage = hasDirectBackdrop || !backdropTags.isEmpty || !parentBackdropTags.isEmpty
    }

    private static func parseISO8601(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = fractional.date(from: value) {
            return parsed
        }

        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let parsed = plain.date(from: value) {
            return parsed
        }

        // Handle 7-digit .NET ticks fractional seconds (e.g. ".0000000Z")
        if let dotIndex = value.firstIndex(of: ".") {
            let afterDot = value.index(after: dotIndex)
            let suffixStart = value[afterDot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) ?? value.endIndex
            let trimmed = String(value[..<dotIndex])
                + "."
                + String(value[afterDot..<suffixStart].prefix(3))
                + String(value[suffixStart...])
            return fractional.date(from: trimmed) ?? plain.date(from: trimmed)
        }

        return nil
    }
}
