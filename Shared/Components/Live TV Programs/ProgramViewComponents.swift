import SwiftUI
import Combine
@preconcurrency import JellyfinAPI

#if os(iOS)
import UIKit
#endif

extension Color {
    static var platformTertiaryFill: Color {
        #if os(tvOS)
        return Color.gray.opacity(0.2)
        #else
        return Color(UIColor.tertiarySystemFill)
        #endif
    }
    static var platformSecondaryBackground: Color {
        #if os(tvOS)
        return Color.gray.opacity(0.1)
        #else
        return Color(UIColor.secondarySystemBackground)
        #endif
    }
}

struct StreamURLItem: Identifiable, Equatable {
    let id: String
    let url: URL
    init(_ url: URL) {
        self.url = url
        self.id = url.absoluteString
    }
}

struct JFProgram: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let overview: String?
    let startDate: Date?
    let endDate: Date?
    let channelId: String?
    let channelName: String?
    let isMovie: Bool
    let isSeries: Bool
    let isNews: Bool
    let isSports: Bool
    let isKids: Bool
    let episodeTitle: String?
    let seriesName: String?
    let runTimeTicks: Int64?
    let officialRating: String?
    let genres: [String]?
    let parentIndexNumber: Int?
    let indexNumber: Int?
    let isRepeat: Bool?
    let isPremiere: Bool?
    let isNew: Bool?
    let seriesId: String?
    let itemId: String?
    let timerId: String?
    let seriesTimerId: String?
    let primaryImageAspectRatio: Double?

    /// True when the Primary image is wider than it is tall (landscape/backdrop-shaped),
    /// as opposed to a typical tall movie poster. Falls back to false (assume portrait)
    /// when the server hasn't given us an aspect ratio.
    var primaryImageIsLandscape: Bool {
        guard let ratio = primaryImageAspectRatio, ratio > 0 else { return false }
        return ratio >= 1.0
    }

    var isLikelyMovie: Bool {
        if isMovie {
            if let ep = episodeTitle, !ep.isEmpty { return false }
            if let sn = seriesName, !sn.isEmpty { return false }
            if parentIndexNumber != nil { return false }
            return true
        }
        return false
    }

    /// Returns true if this program represents a new episode / premiere airing
    /// as opposed to a rerun or repeat.
    var isNewEpisode: Bool {
        if isNew == true { return true }
        if isPremiere == true { return true }
        if isNew == false || isRepeat == true { return false }
        let hasEpisodeOrSeries = (episodeTitle?.isEmpty == false)
            || (seriesName?.isEmpty == false)
            || (parentIndexNumber != nil)
        return (isRepeat == false || isRepeat == nil) && hasEpisodeOrSeries
    }

    var runTimeSeconds: TimeInterval {
        if let t = runTimeTicks { return Double(t) / 10_000_000.0 } else { return 0 }
    }

    var airingKey: String {
        id + "|" + (channelId ?? "") + "|" + String(Int(startDate?.timeIntervalSince1970 ?? 0))
    }

    init?(json: [String: Any]) {
        guard let id = json["Id"] as? String ?? json["ProgramId"] as? String else { return nil }
        self.id = id
        self.name = json["Name"] as? String ?? ""
        self.overview = json["Overview"] as? String

        let isoFrac = ISO8601DateFormatter(); isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter(); isoPlain.formatOptions = [.withInternetDateTime]
        func trimFractionTo3(_ s: String) -> String {
            guard let dot = s.firstIndex(of: ".") else { return s }
            let afterDot = s.index(after: dot)
            let tzIndex: String.Index = {
                if let z = s[afterDot...].firstIndex(of: "Z") { return z }
                if let zLower = s[afterDot...].firstIndex(of: "z") { return zLower }
                if let plus = s[afterDot...].firstIndex(of: "+") { return plus }
                if let minus = s[afterDot...].firstIndex(of: "-") { return minus }
                return s.endIndex
            }()
            return String(s[..<dot]) + "." + String(String(s[afterDot..<tzIndex]).prefix(3)) + String(s[tzIndex...])
        }
        func parse(_ sIn: String) -> Date? {
            var candidate = sIn.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isEmpty else { return nil }
            if let tIdx = candidate.firstIndex(of: " "), candidate.count > 10, !candidate.contains("T") {
                candidate.replaceSubrange(tIdx...tIdx, with: "T")
            }
            if let d = isoFrac.date(from: candidate) ?? isoPlain.date(from: candidate) { return d }
            let trimmed = trimFractionTo3(candidate)
            if trimmed != candidate, let d = isoFrac.date(from: trimmed) ?? isoPlain.date(from: trimmed) { return d }
            // Fallback for timezone-less UTC strings (e.g. "2026-12-13T19:00:00" or "2026-12-13T19:00:00.000")
            if !trimmed.hasSuffix("Z") && !trimmed.dropFirst(10).contains("+") && !trimmed.dropFirst(10).contains("-") {
                let withZ = trimmed + "Z"
                if let d = isoFrac.date(from: withZ) ?? isoPlain.date(from: withZ) { return d }
            }
            return nil
        }
        if let s = (json["StartDate"] as? String) ?? (json["StartDateUtc"] as? String) ?? (json["PremiereDate"] as? String) { self.startDate = parse(s) } else { self.startDate = nil }
        if let e = (json["EndDate"] as? String) ?? (json["EndDateUtc"] as? String) { self.endDate = parse(e) } else { self.endDate = nil }
        self.channelId = json["ChannelId"] as? String
        self.channelName = json["ChannelName"] as? String
        self.isMovie = (json["IsMovie"] as? Bool) ?? false
        self.isSeries = (json["IsSeries"] as? Bool) ?? false
        self.isNews = (json["IsNews"] as? Bool) ?? false
        self.isSports = (json["IsSports"] as? Bool) ?? false
        self.isKids = (json["IsKids"] as? Bool) ?? false
        self.episodeTitle = json["EpisodeTitle"] as? String ?? json["Subtitle"] as? String
        self.seriesName = json["SeriesName"] as? String
        if let ticks = json["RunTimeTicks"] as? Int64 { self.runTimeTicks = ticks }
        else if let n = json["RunTimeTicks"] as? NSNumber { self.runTimeTicks = n.int64Value }
        else { self.runTimeTicks = nil }
        self.officialRating = json["OfficialRating"] as? String
        if let gs = json["Genres"] as? [String] { self.genres = gs }
        else if let any = json["Genres"] as? [Any] { self.genres = any.compactMap { $0 as? String } }
        else { self.genres = nil }
        if let s = json["ParentIndexNumber"] as? Int { self.parentIndexNumber = s }
        else if let ns = json["ParentIndexNumber"] as? NSNumber { self.parentIndexNumber = ns.intValue }
        else { self.parentIndexNumber = nil }
        if let e = json["IndexNumber"] as? Int { self.indexNumber = e }
        else if let ne = json["IndexNumber"] as? NSNumber { self.indexNumber = ne.intValue }
        else { self.indexNumber = nil }
        self.isRepeat = json["IsRepeat"] as? Bool
        self.isPremiere = json["IsPremiere"] as? Bool
        self.isNew = json["IsNew"] as? Bool
        self.seriesId = json["SeriesId"] as? String
        self.itemId = json["ItemId"] as? String
        self.timerId = json["TimerId"] as? String
        self.seriesTimerId = json["SeriesTimerId"] as? String
        if let ratio = json["PrimaryImageAspectRatio"] as? Double { self.primaryImageAspectRatio = ratio }
        else if let n = json["PrimaryImageAspectRatio"] as? NSNumber { self.primaryImageAspectRatio = n.doubleValue }
        else { self.primaryImageAspectRatio = nil }
    }

    init(copying other: JFProgram, channelName: String?) {
        self.id = other.id; self.name = other.name; self.overview = other.overview
        self.startDate = other.startDate; self.endDate = other.endDate
        self.channelId = other.channelId; self.channelName = channelName ?? other.channelName
        self.isMovie = other.isMovie; self.isSeries = other.isSeries
        self.isNews = other.isNews; self.isSports = other.isSports; self.isKids = other.isKids
        self.episodeTitle = other.episodeTitle; self.seriesName = other.seriesName
        self.runTimeTicks = other.runTimeTicks; self.officialRating = other.officialRating
        self.genres = other.genres; self.parentIndexNumber = other.parentIndexNumber
        self.indexNumber = other.indexNumber; self.isRepeat = other.isRepeat
        self.isPremiere = other.isPremiere; self.isNew = other.isNew
        self.seriesId = other.seriesId; self.itemId = other.itemId
        self.timerId = other.timerId; self.seriesTimerId = other.seriesTimerId
        self.primaryImageAspectRatio = other.primaryImageAspectRatio
    }

    init?(baseItem item: BaseItemDto, resolvedChannelName: String? = nil) {
        let fallbackId: String? = {
            if let id = item.id, !id.isEmpty { return id }
            if let cid = item.channelId, let start = item.startDate {
                return "epg_\(cid)_\(Int(start.timeIntervalSince1970))"
            }
            return nil
        }()
        guard let resolvedId = fallbackId else { return nil }
        self.id = resolvedId
        self.name = item.name ?? ""
        self.overview = item.overview
        self.startDate = item.startDate
        self.endDate = item.endDate
        self.channelId = item.channelId
        self.channelName = resolvedChannelName ?? item.channelName
        self.isMovie = item.isMovie ?? false
        self.isSeries = item.isSeries ?? false
        self.isNews = item.isNews ?? false
        self.isSports = item.isSports ?? false
        self.isKids = item.isKids ?? false
        self.episodeTitle = item.episodeTitle
        self.seriesName = item.seriesName
        self.runTimeTicks = item.runTimeTicks
        self.officialRating = item.officialRating
        self.genres = item.genres
        self.parentIndexNumber = item.parentIndexNumber
        self.indexNumber = item.indexNumber
        self.isRepeat = item.isRepeat
        self.isPremiere = item.isPremiere
        self.isNew = item.isNew
        self.seriesId = item.seriesId
        self.itemId = item.id
        self.timerId = item.timerId
        self.seriesTimerId = item.seriesTimerId
        self.primaryImageAspectRatio = item.primaryImageAspectRatio
    }

    var asBaseItemDto: BaseItemDto {
        BaseItemDto(
            id: id,
            name: name,
            startDate: startDate,
            endDate: endDate,
            overview: overview,
            channelId: channelId,
            channelName: channelName,
            mediaSources: nil,
            officialRating: officialRating,
            episodeTitle: episodeTitle,
            parentIndexNumber: parentIndexNumber,
            indexNumber: indexNumber,
            isRepeat: isRepeat,
            isPremiere: isPremiere,
            isNew: isNew,
            isMovie: isMovie,
            isSports: isSports,
            isNews: isNews,
            isKids: isKids,
            seriesName: seriesName,
            genres: genres,
            runTimeTicks: runTimeTicks,
            primaryImageAspectRatio: primaryImageAspectRatio,
            timerId: timerId,
            seriesTimerId: seriesTimerId,
            seriesId: seriesId,
            isSeries: isSeries
        )
    }

    static func == (lhs: JFProgram, rhs: JFProgram) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
final class ProgramViewModel: ObservableObject {

    @Published var displayedUpcoming: [JFProgram] = []
    @Published var relatedServer: [JFProgram] = []
    @Published var loadRelatedImages: Bool = false
    @Published var resolvedChannelId: String? = nil
    @Published var resolvedChannelName: String? = nil
    @Published var resolvedPrimaryImageAspectRatio: Double? = nil
    @Published var isLoadingUpcoming: Bool = true
    @Published var isLoadingRelated: Bool = true
    @Published var streamItem: StreamURLItem? = nil
    @Published var playbackErrorMessage: String? = nil

    @Published var scheduledNotificationCount: Int = 0

    @Published var isLoadingMoreUpcoming: Bool = false
    @Published var hasMoreUpcoming: Bool = true
    private var upcomingDaysOffset: Int = 0
    private var seenUpcomingKeys: Set<String> = []

    let program: JFProgram
    private let appState: AppState

    init(program: JFProgram, appState: AppState) {
        self.program = program
        self.appState = appState
    }

    var effectiveChannelId: String? { program.channelId ?? resolvedChannelId }

    /// True when the movie's actual Primary image is landscape-shaped rather than
    /// a typical portrait poster. Prefers the aspect ratio already on `program`
    /// (e.g. when it came from a list that requested PrimaryImageAspectRatio);
    /// falls back to whatever ensureProgramDetails() resolved from the server.
    var effectivePrimaryImageIsLandscape: Bool {
        let ratio = program.primaryImageAspectRatio ?? resolvedPrimaryImageAspectRatio
        guard let ratio, ratio > 0 else { return false }
        return ratio >= 1.0
    }

    var channelName: String {
        if let name = resolvedChannelName, !name.isEmpty { return name }
        if let explicit = program.channelName, !explicit.isEmpty { return explicit }
        if let cid = effectiveChannelId, let cached = appState.channelNames[cid] { return cached }
        return "Unknown Channel"
    }

    var timeLine: String {
        guard let start = program.startDate else { return "" }
        let end: Date? = {
            if let e = program.endDate { return e }
            if let ticks = program.runTimeTicks { return start.addingTimeInterval(TimeInterval(Double(ticks) / 10_000_000.0)) }
            return nil
        }()
        let dateFmt = DateFormatter(); dateFmt.dateStyle = .medium; dateFmt.timeStyle = .none
        let timeFmt = DateFormatter(); timeFmt.dateStyle = .none; timeFmt.timeStyle = .short
        if let end {
            if Calendar.current.isDate(start, inSameDayAs: end) {
                return "\(dateFmt.string(from: start)) • \(timeFmt.string(from: start)) - \(timeFmt.string(from: end))"
            } else {
                return "\(dateFmt.string(from: start)) \(timeFmt.string(from: start)) - \(dateFmt.string(from: end)) \(timeFmt.string(from: end))"
            }
        } else {
            return "\(dateFmt.string(from: start)) • \(timeFmt.string(from: start))"
        }
    }

    var progressRatio: Double? {
        guard let start = program.startDate else { return nil }
        let end: Date? = program.endDate ?? (program.runTimeTicks.map { start.addingTimeInterval(TimeInterval(Double($0) / 10_000_000.0)) })
        guard let end, start <= Date(), Date() <= end else { return nil }
        let total = end.timeIntervalSince(start); guard total > 1 else { return nil }
        return min(max(Date().timeIntervalSince(start) / total, 0), 1)
    }

    var isLive: Bool { progressRatio != nil }

    var showNew: Bool {
        let notRepeat = (program.isRepeat == false) || (program.isRepeat == nil)
        let hasEpisodeOrSeries = (program.episodeTitle?.isEmpty == false)
            || (program.seriesName?.isEmpty == false)
            || (program.parentIndexNumber != nil)
        return notRepeat && hasEpisodeOrSeries
    }

    var relatedPrograms: [JFProgram] { relatedServer }
    var combinedUpcoming: [JFProgram] { displayedUpcoming }

    func chips() -> [String] {
        var arr: [String] = []
        if program.isNews { arr.append("News") }
        if program.isSports { arr.append("Sports") }
        if program.isKids { arr.append("Kids") }
        if let genres = program.genres, !genres.isEmpty { arr.append(contentsOf: genres.prefix(3)) }
        return arr
    }

    func primarySubtitleLine() -> String? {
        var parts: [String] = []
        if let s = program.parentIndexNumber, let e = program.indexNumber {
            parts.append(String(format: "S%02dE%02d", s, e))
        }
        if let ep = program.episodeTitle, !ep.isEmpty { parts.append(ep) }
        else if let series = program.seriesName, !series.isEmpty, series != program.name { parts.append(series) }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    func buildChannel() -> LiveTvChannelDto? {
        guard let cid = effectiveChannelId else { return nil }
        return LiveTvChannelDto(
            id: cid, name: channelName, number: nil,
            startDate: program.startDate, endDate: program.endDate,
            baseURL: appState.serverURL
        )
    }

    var notificationGroupKey: String {
        if let sid = program.seriesId, !sid.isEmpty { return "series.\(sid)" }
        let title = program.seriesName?.isEmpty == false ? program.seriesName! : program.name
        return "title.\(normTitle(title))"
    }

    func refreshScheduledNotificationCount() {
        #if os(iOS)
        scheduledNotificationCount = NotificationManager.shared.pendingCount(for: notificationGroupKey)
        #else
        scheduledNotificationCount = 0
        #endif
    }

    #if os(iOS)
    func scheduleNotificationsForUpcoming(config: NotificationConfiguration) async {
        var airings = displayedUpcoming
        if let start = program.startDate, start > Date() {
            airings.append(program)
        }
        let enrichedAirings = airings.map { airing -> JFProgram in
            if let name = airing.channelName, !name.isEmpty, name != "Live TV" {
                return airing
            }
            if let cid = airing.channelId, let cached = appState.channelNames[cid], !cached.isEmpty {
                return JFProgram(copying: airing, channelName: cached)
            }
            if let name = resolvedChannelName, !name.isEmpty {
                return JFProgram(copying: airing, channelName: name)
            }
            return airing
        }
        let count = await NotificationManager.shared.scheduleNotifications(
            for: enrichedAirings, groupKey: notificationGroupKey, config: config, channelNames: appState.channelNames
        )
        scheduledNotificationCount = count
    }
    #endif

    func cancelAllNotifications() {
        #if os(iOS)
        NotificationManager.shared.cancelAllNotifications(for: notificationGroupKey)
        #endif
        scheduledNotificationCount = 0
    }

    func onAppear() {
        if resolvedChannelName == nil {
            if let explicit = program.channelName, !explicit.isEmpty {
                resolvedChannelName = explicit
            } else if let cid = program.channelId, let cached = appState.channelNames[cid], !cached.isEmpty {
                resolvedChannelName = cached
                resolvedChannelId = cid
            }
        }
    }

    func load() async {
        isLoadingUpcoming = true
        isLoadingRelated = true
        loadRelatedImages = false
        displayedUpcoming = []
        relatedServer = []
        upcomingDaysOffset = 0
        seenUpcomingKeys = []
        hasMoreUpcoming = true

        await ensureProgramDetails()
        await ensureChannelName()
        refreshScheduledNotificationCount()

        // These two were previously awaited one after another, which meant
        // "Related" never started fetching until "Upcoming" fully finished.
        // They're mostly independent, so run them concurrently. The one spot
        // fetchRelatedPrograms() actually needs displayedUpcoming (its
        // fallback path) explicitly awaits upcomingTask first.
        let upcomingTask = Task { await fetchNextUpcomingPage() }
        await fetchRelatedPrograms(upcomingTask: upcomingTask)
        await upcomingTask.value

        isLoadingUpcoming = false
        isLoadingRelated = false
    }

    func startPlayback() async {
        guard let cid = effectiveChannelId else { return }
        if let streamURLString = await JFOpenLiveStreamService.resolveStreamURL(appState: appState, channelId: cid) {
            if let url = URL(string: streamURLString) {
                appState.currentProgramTitle = program.name
                appState.currentProgramSubtitle = primarySubtitleLine()
                appState.currentProgramId = program.itemId ?? program.id
                appState.currentProgramGenres = program.genres
                appState.currentProgramIsMovie = program.isLikelyMovie
                appState.currentProgramStartDate = program.startDate
                appState.currentProgramEndDate = program.endDate
                streamItem = StreamURLItem(url)
                playbackErrorMessage = nil
            } else {
                playbackErrorMessage = "Unable to play this channel. The stream URL is invalid."
            }
        } else {
            playbackErrorMessage = "Unable to play \(channelName). No stream is available."
        }
    }

    private nonisolated func normTitle(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(.whitespaces)
        let filtered = s.lowercased().unicodeScalars.filter { allowed.contains($0) }
        return String(String.UnicodeScalarView(filtered))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated func fetchPrograms(serverURL: String, authHeader: String, from basePath: String = "/LiveTv/Programs", params baseParams: [URLQueryItem]) async -> [JFProgram] {
        guard !serverURL.isEmpty else { return [] }

        func attempt(_ items: [URLQueryItem]) async -> [JFProgram]? {
            guard let base = URL(string: serverURL)?.appendingPathComponent(basePath) else { return nil }
            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            comps?.queryItems = items
            guard let url = comps?.url else { return nil }
            var req = URLRequest(url: url); req.httpMethod = "GET"
            if !authHeader.isEmpty { req.setValue(authHeader, forHTTPHeaderField: "Authorization") }
            
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
                
                if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    return arr.compactMap { JFProgram(json: $0) }
                }
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let items = obj["Items"] as? [[String: Any]] {
                        return items.compactMap { JFProgram(json: $0) }
                    }
                    if let total = obj["TotalRecordCount"] as? Int, total == 0 {
                        return []
                    }
                    return []
                }
            } catch {
                return nil
            }
            return nil
        }

        if let list = await attempt(baseParams) { return list }
        if let list = await attempt(baseParams.map { qi in
            if qi.name == "MinStartDate" { return URLQueryItem(name: "StartDateUtc", value: qi.value) }
            if qi.name == "MaxStartDate" { return URLQueryItem(name: "EndDateUtc", value: qi.value) }
            return qi
        }) { return list }
        if let list = await attempt(baseParams.map { qi in
            if qi.name == "MinStartDate" { return URLQueryItem(name: "startDate", value: qi.value) }
            if qi.name == "MaxStartDate" { return URLQueryItem(name: "endDate", value: qi.value) }
            return qi
        }) { return list }
        return []
    }

    private func ensureProgramDetails() async {
        let needsAspectRatio = program.primaryImageAspectRatio == nil
        if program.channelId != nil, (program.channelName?.isEmpty == false), !needsAspectRatio { return }
        guard !appState.serverURL.isEmpty,
              let url = URL(string: appState.serverURL)?.appendingPathComponent("/Items/\(program.id)") else { return }
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "fields", value: "ChannelId,ChannelName,RunTimeTicks,OfficialRating,Genres,SeriesName,EpisodeTitle,ParentIndexNumber,IndexNumber,IsRepeat,SeriesId,ItemId,PrimaryImageAspectRatio")]
        var req = URLRequest(url: comps?.url ?? url); req.httpMethod = "GET"
        if !appState.accessToken.isEmpty { req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let cid = obj["ChannelId"] as? String { resolvedChannelId = cid }
                if let cname = obj["ChannelName"] as? String, !cname.isEmpty {
                    resolvedChannelName = cname
                    if let cid = resolvedChannelId { appState.channelNames[cid] = cname }
                }
                if needsAspectRatio {
                    if let ratio = obj["PrimaryImageAspectRatio"] as? Double { resolvedPrimaryImageAspectRatio = ratio }
                    else if let n = obj["PrimaryImageAspectRatio"] as? NSNumber { resolvedPrimaryImageAspectRatio = n.doubleValue }
                }
            }
        } catch { }
    }

    private func ensureChannelName() async {
        guard let cid = effectiveChannelId else { return }
        if let name = appState.channelNames[cid], !name.isEmpty { return }
        guard !appState.serverURL.isEmpty,
              let url = URL(string: appState.serverURL)?.appendingPathComponent("/LiveTv/Channels/\(cid)") else { return }
        var req = URLRequest(url: url); req.httpMethod = "GET"
        if !appState.accessToken.isEmpty { req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let name = obj["Name"] as? String {
                appState.channelNames[cid] = name
                resolvedChannelName = name
            }
        } catch { }
    }

    func fetchNextUpcomingPage() async {
        guard !isLoadingMoreUpcoming && hasMoreUpcoming else { return }
        isLoadingMoreUpcoming = true
        
        let now = Date()
        guard let windowStart = Calendar.current.date(byAdding: .day, value: upcomingDaysOffset, to: now),
              let windowEnd = Calendar.current.date(byAdding: .day, value: upcomingDaysOffset + 14, to: now) else {
            isLoadingMoreUpcoming = false
            return
        }
        
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime]
        let minStart = iso.string(from: windowStart)
        let maxStart = iso.string(from: windowEnd)
        
        let targetSeriesId = program.seriesId
        let term = program.seriesName?.isEmpty == false ? program.seriesName! : program.name
        let nameKey = normTitle(program.name)
        let seriesNameKey = program.seriesName.flatMap { $0.isEmpty ? nil : normTitle($0) }
        
        let serverURL = appState.serverURL
        let authHeader = appState.getAuthorizationHeader()
        let channelId = effectiveChannelId
        
        let baseParams: [URLQueryItem] = [
            URLQueryItem(name: "MinStartDate", value: minStart),
            URLQueryItem(name: "MaxStartDate", value: maxStart),
            URLQueryItem(name: "Limit", value: "3000"),
            URLQueryItem(name: "Fields", value: "Overview,OfficialRating,Genres,SeriesName,EpisodeTitle,RunTimeTicks,ParentIndexNumber,IndexNumber,ChannelId,ChannelName,IsRepeat,IsPremiere,IsNew,SeriesId,ItemId,PrimaryImageAspectRatio")
        ]
        
        var allFound: [JFProgram] = []
        
        async let channelFuture: [JFProgram] = {
            guard let cid = channelId else { return [] }
            var p = baseParams
            p.append(URLQueryItem(name: "channelIds", value: cid))
            if let uid = appState.user?.id { p.append(URLQueryItem(name: "userId", value: uid)) }
            let sched = await fetchPrograms(serverURL: serverURL, authHeader: authHeader, params: p)
            return sched.filter { ($0.startDate ?? .distantPast) > windowStart }
        }()
        
        async let searchFuture: [JFProgram] = {
            var p = baseParams
            p.append(URLQueryItem(name: "SearchTerm", value: term))
            p.append(URLQueryItem(name: "IncludeItemTypes", value: "Program"))
            p.append(URLQueryItem(name: "Recursive", value: "true"))
            if let uid = appState.user?.id { p.append(URLQueryItem(name: "userId", value: uid)) }
            return await fetchPrograms(serverURL: serverURL, authHeader: authHeader, from: "/Items", params: p)
        }()

        async let seriesFuture: [JFProgram] = {
            guard let sid = targetSeriesId, !sid.isEmpty else { return [] }
            var p = baseParams
            p.append(URLQueryItem(name: "SeriesId", value: sid))
            p.append(URLQueryItem(name: "librarySeriesId", value: sid))
            if let uid = appState.user?.id { p.append(URLQueryItem(name: "userId", value: uid)) }
            return await fetchPrograms(serverURL: serverURL, authHeader: authHeader, from: "/LiveTv/Programs", params: p)
        }()
        
        async let nameFuture: [JFProgram] = {
            var p = baseParams
            p.append(URLQueryItem(name: "Name", value: term))
            if let uid = appState.user?.id { p.append(URLQueryItem(name: "userId", value: uid)) }
            return await fetchPrograms(serverURL: serverURL, authHeader: authHeader, from: "/LiveTv/Programs", params: p)
        }()
        
        let (chRes, res1, res2, res3) = await (channelFuture, searchFuture, seriesFuture, nameFuture)
        allFound.append(contentsOf: chRes)
        allFound.append(contentsOf: res1)
        allFound.append(contentsOf: res2)
        allFound.append(contentsOf: res3)
        
        let targetSeries = program.seriesName?.isEmpty == false ? program.seriesName : nil
        
        let matched = allFound.filter { p in
            guard let s = p.startDate, s > windowStart, p.id != program.id else { return false }
            
            if p.channelId == effectiveChannelId {
                if let ts = targetSeries {
                    if p.seriesName == ts { return true }
                } else if p.name.caseInsensitiveCompare(program.name) == .orderedSame {
                    return true
                }
            }
            
            let pName = normTitle(p.name)
            let pSeries = p.seriesName.flatMap { $0.isEmpty ? nil : normTitle($0) }
            
            if pName == nameKey { return true }
            if let csk = seriesNameKey, let psk = pSeries, csk == psk { return true }
            if let csk = seriesNameKey, pName == csk { return true }
            if let sid = targetSeriesId, !sid.isEmpty, p.seriesId == sid { return true }
            
            return false
        }
        
        var newResults: [JFProgram] = []
        for p in matched.sorted(by: { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }) {
            guard let start = p.startDate else { continue }
            let key = p.id + "|" + (p.channelId ?? "") + "|" + String(Int(start.timeIntervalSince1970))
            if seenUpcomingKeys.insert(key).inserted {
                let enriched: JFProgram
                if (p.channelName == nil || p.channelName?.isEmpty == true),
                   let cid = p.channelId, let cached = appState.channelNames[cid], !cached.isEmpty {
                    enriched = JFProgram(copying: p, channelName: cached)
                } else {
                    enriched = p
                }
                newResults.append(enriched)
            }
        }
        
        displayedUpcoming.append(contentsOf: newResults)
        upcomingDaysOffset += 14
        
        if upcomingDaysOffset >= 42 || newResults.isEmpty {
            hasMoreUpcoming = false
        }
        
        isLoadingMoreUpcoming = false
    }

    private func scoreAndFilter(pool: [JFProgram]) -> [JFProgram] {
        let baseGenres = Set(program.genres ?? [])
        let cid = effectiveChannelId
        let currentNameKey = normTitle(program.name)
        let currentSeriesKey = program.seriesName.flatMap { $0.isEmpty ? nil : normTitle($0) }

        var scored: [(JFProgram, Int)] = []
        for p in pool where p.id != program.id {
            let pNameKey = normTitle(p.name)
            let pSeriesKey = p.seriesName.flatMap { $0.isEmpty ? nil : normTitle($0) }

            if pNameKey == currentNameKey { continue }
            if let csk = currentSeriesKey, let psk = pSeriesKey, csk == psk { continue }
            if let csk = currentSeriesKey, pNameKey == csk { continue }
            if let psk = pSeriesKey, psk == currentNameKey { continue }

            var score = 0
            if let cid, let pcid = p.channelId, cid == pcid { score += 10 }
            let overlap = baseGenres.intersection(Set(p.genres ?? []))
            if !overlap.isEmpty { score += overlap.count * 6 }
            if program.isLikelyMovie && p.isLikelyMovie { score += 2 }
            if program.isSeries && p.isSeries { score += 2 }
            if program.isNews && p.isNews { score += 12 }
            if program.isSports && p.isSports { score += 12 }
            if program.isKids && p.isKids { score += 8 }
            if score > 0 { scored.append((p, score)) }
        }

        var seen: Set<String> = []
        var seenNames: Set<String> = []
        var result: [JFProgram] = []
        
        for (p, _) in scored.sorted(by: { lhs, rhs in
            lhs.1 == rhs.1 ? (lhs.0.startDate ?? .distantFuture) < (rhs.0.startDate ?? .distantFuture) : lhs.1 > rhs.1
        }) {
            let key = p.id + "|" + (p.channelId ?? "") + "|" + String(Int(p.startDate?.timeIntervalSince1970 ?? 0))
            guard seen.insert(key).inserted else { continue }

            let displayTitle = p.seriesName?.isEmpty == false ? normTitle(p.seriesName!) : normTitle(p.name)
            guard seenNames.insert(displayTitle).inserted else { continue }

            result.append(p)
            if result.count >= 20 { break }
        }
        return result
    }

    private func fetchRelatedPrograms(upcomingTask: Task<Void, Never>? = nil) async {
        let now = Date()
        guard let past = Calendar.current.date(byAdding: .hour, value: -6, to: now),
              let future = Calendar.current.date(byAdding: .day, value: 7, to: now) else { return }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime]
        var baseParams: [URLQueryItem] = [
            URLQueryItem(name: "MinStartDate", value: iso.string(from: past)),
            URLQueryItem(name: "MaxStartDate", value: iso.string(from: future)),
            URLQueryItem(name: "Limit", value: "300"),
            URLQueryItem(name: "fields", value: "Overview,OfficialRating,Genres,SeriesName,EpisodeTitle,RunTimeTicks,ParentIndexNumber,IndexNumber,ChannelId,ChannelName,IsRepeat,SeriesId,ItemId,PrimaryImageAspectRatio")
        ]
        
        let serverURL = appState.serverURL
        let authHeader = appState.getAuthorizationHeader()
        
        if let uid = appState.user?.id { baseParams.append(URLQueryItem(name: "userId", value: uid)) }

        var pool: [JFProgram] = []
        let tags = chips()
        let topGenres = Array(Set(program.genres ?? [])).prefix(2)
        let cId = effectiveChannelId

        async let similarFuture = fetchSimilarRelated(serverURL: serverURL, authHeader: authHeader)

        await withTaskGroup(of: [JFProgram].self) { group in
            for tag in tags {
                group.addTask {
                    var q = baseParams
                    switch tag.lowercased() {
                    case "news": q.append(URLQueryItem(name: "isNews", value: "true"))
                    case "sports": q.append(URLQueryItem(name: "isSports", value: "true"))
                    case "kids": q.append(URLQueryItem(name: "isKids", value: "true"))
                    default: q.append(URLQueryItem(name: "genres", value: tag))
                    }
                    return await self.fetchPrograms(serverURL: serverURL, authHeader: authHeader, params: q)
                }
            }

            if !topGenres.isEmpty {
                group.addTask {
                    var q = baseParams
                    q.append(URLQueryItem(name: "genres", value: topGenres.joined(separator: ",")))
                    if self.program.isLikelyMovie { q.append(URLQueryItem(name: "IsMovie", value: "true")) }
                    if self.program.isSeries { q.append(URLQueryItem(name: "IsSeries", value: "true")) }
                    return await self.fetchPrograms(serverURL: serverURL, authHeader: authHeader, params: q)
                }
            }

            if let channelId = cId {
                group.addTask {
                    var q = baseParams; q.append(URLQueryItem(name: "channelIds", value: channelId))
                    return await self.fetchPrograms(serverURL: serverURL, authHeader: authHeader, params: q)
                }
            }

            for await results in group {
                pool.append(contentsOf: results)
                if pool.count > 40 {
                    let newScores = self.scoreAndFilter(pool: pool)
                    if newScores.count >= 8 {
                        self.relatedServer = newScores
                        self.isLoadingRelated = false
                        self.loadRelatedImages = true
                    }
                }
            }
        }

        var final = scoreAndFilter(pool: pool)
        let similar = await similarFuture
        if !similar.isEmpty {
            final.insert(contentsOf: scoreAndFilter(pool: similar), at: 0)
        }

        if final.isEmpty {
            // Only path that needs displayedUpcoming — make sure the
            // concurrently-running upcoming fetch has actually populated it.
            await upcomingTask?.value
            var seen: Set<String> = []
            var fallback: [JFProgram] = []
            for p in displayedUpcoming.filter({ $0.id != program.id }).sorted(by: { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }) {
                let key = p.id + "|" + (p.channelId ?? "") + "|" + String(Int(p.startDate?.timeIntervalSince1970 ?? 0))
                if seen.insert(key).inserted { fallback.append(p) }
                if fallback.count >= 30 { break }
            }
            final = scoreAndFilter(pool: fallback)
        }

        var seenNames: Set<String> = []
        final = final.filter { p in
            let displayTitle = p.seriesName?.isEmpty == false ? normTitle(p.seriesName!) : normTitle(p.name)
            return seenNames.insert(displayTitle).inserted
        }

        if !final.isEmpty { relatedServer = Array(final.prefix(20)) }
        isLoadingRelated = false
        loadRelatedImages = true
    }

    private nonisolated func fetchSimilarRelated(serverURL: String, authHeader: String) async -> [JFProgram] {
        guard !serverURL.isEmpty else { return [] }
        let targetId = program.itemId ?? program.id
        guard let base = URL(string: serverURL)?.appendingPathComponent("/Items/\(targetId)/Similar") else { return [] }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        var q: [URLQueryItem] = [URLQueryItem(name: "Limit", value: "40")]
        if program.isLikelyMovie { q.append(URLQueryItem(name: "IncludeItemTypes", value: "Movie")) }
        if program.isSeries { q.append(URLQueryItem(name: "IncludeItemTypes", value: "Series,Episode")) }
        comps?.queryItems = q
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url); req.httpMethod = "GET"
        if !authHeader.isEmpty { req.setValue(authHeader, forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            var out: [JFProgram] = []
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = obj["Items"] as? [[String: Any]] { out = items.compactMap { JFProgram(json: $0) } }
            else if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] { out = arr.compactMap { JFProgram(json: $0) } }
            
            var seen: Set<String> = []
            let nameKey = normTitle(program.name)
            let seriesKey = program.seriesName.flatMap { $0.isEmpty ? nil : normTitle($0) }
            
            return Array(out
                .filter { seen.insert($0.id).inserted }
                .filter { p in
                    let pNameKey = normTitle(p.name)
                    let pSeriesKey = p.seriesName.flatMap { $0.isEmpty ? nil : normTitle($0) }
                    if pNameKey == nameKey { return false }
                    if let csk = seriesKey, let psk = pSeriesKey, csk == psk { return false }
                    if let csk = seriesKey, pNameKey == csk { return false }
                    if let psk = pSeriesKey, psk == nameKey { return false }
                    return true
                }
                .prefix(20))
        } catch { return [] }
    }
}

struct UpcomingSkeletonRow: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.platformTertiaryFill)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.platformTertiaryFill)
                    .frame(width: 160, height: 14)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.platformTertiaryFill)
                    .frame(width: 100, height: 11)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .redacted(reason: .placeholder)
    }
}

struct UpcomingSkeletonView: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { _ in
                UpcomingSkeletonRow()
                Divider().padding(.leading, 8)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.platformSecondaryBackground))
    }
}

struct RelatedSkeletonView: View {
    private let cardWidth: CGFloat = 140
    private let cardHeight: CGFloat = 90

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<4, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.platformTertiaryFill)
                            .frame(width: cardWidth, height: cardHeight)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.platformTertiaryFill)
                            .frame(width: cardWidth * 0.7, height: 11)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.platformTertiaryFill)
                            .frame(width: cardWidth * 0.5, height: 10)
                    }
                    .redacted(reason: .placeholder)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

struct LiveBadge: View {
    private var dotSize: CGFloat {
        #if os(tvOS)
        14
        #else
        10
        #endif
    }
    private var spacing: CGFloat {
        #if os(tvOS)
        6
        #else
        4
        #endif
    }

    var body: some View {
        HStack(spacing: spacing) {
            Circle().fill(Color.red).frame(width: dotSize, height: dotSize)
            Text("LIVE")
                #if os(tvOS)
                .font(.system(size: 18, weight: .bold))
                #else
                .font(.caption).bold()
                #endif
                .foregroundColor(.red)
        }
    }
}

#if os(iOS)
struct NotifyMeButton: View {
    @ObservedObject var viewModel: ProgramViewModel
    var config: NotificationConfiguration = NotificationConfiguration()

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Task { await viewModel.scheduleNotificationsForUpcoming(config: config) }
            } label: {
                Label(
                    viewModel.scheduledNotificationCount > 0
                        ? "Update Reminders (\(viewModel.scheduledNotificationCount))"
                        : "Notify Me",
                    systemImage: "bell"
                )
            }

            if viewModel.scheduledNotificationCount > 0 {
                Button(role: .destructive) {
                    viewModel.cancelAllNotifications()
                } label: {
                    Label("Cancel All", systemImage: "bell.slash")
                }
            }
        }
    }
}
#endif

struct UpcomingProgramRow: View {
    let program: JFProgram
    let referenceName: String
    let referenceStart: Date?
    @EnvironmentObject private var appState: AppState

    @State private var fetchedChannelName: String? = nil

    private var showName: Bool { program.name.caseInsensitiveCompare(referenceName) != .orderedSame }
    private var seasonEpisode: String? {
        if let s = program.parentIndexNumber, let e = program.indexNumber { return String(format: "S%02dE%02d", s, e) }
        return nil
    }
    private var subtitle: String? {
        if let ep = program.episodeTitle, !ep.isEmpty { return ep }
        if let series = program.seriesName, !series.isEmpty, series != program.name { return series }
        return nil
    }
    
    private var displayChannelName: String? {
        if let name = program.channelName, !name.isEmpty { return name }
        if let id = program.channelId, let cached = appState.channelNames[id], !cached.isEmpty { return cached }
        return fetchedChannelName
    }
    
    private var showNew: Bool {
        let notRepeat = (program.isRepeat == false) || (program.isRepeat == nil)
        let hasEpisodeOrSeries = (program.episodeTitle?.isEmpty == false)
            || (program.seriesName?.isEmpty == false)
            || (program.parentIndexNumber != nil)
        return notRepeat && hasEpisodeOrSeries
    }
    @ViewBuilder private var newBadge: some View {
        Text("New")
            #if os(tvOS)
            .font(.system(size: 16, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            #else
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            #endif
            .foregroundColor(.white)
            .background(Color.blue)
            .cornerRadius(4)
    }

    private var iconSize: CGFloat {
        #if os(tvOS)
        64
        #else
        44
        #endif
    }
    private var rowSpacing: CGFloat {
        #if os(tvOS)
        18
        #else
        12
        #endif
    }
    private var rowHorizontalPadding: CGFloat {
        #if os(tvOS)
        20
        #else
        12
        #endif
    }
    private var rowVerticalPadding: CGFloat {
        #if os(tvOS)
        14
        #else
        8
        #endif
    }
    private var titleFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .semibold)
        #else
        .headline
        #endif
    }
    private var subtitleFont: Font {
        #if os(tvOS)
        .system(size: 20)
        #else
        .subheadline
        #endif
    }
    private var captionFont: Font {
        #if os(tvOS)
        .system(size: 18)
        #else
        .caption
        #endif
    }
    private var caption2Font: Font {
        #if os(tvOS)
        .system(size: 16)
        #else
        .caption2
        #endif
    }

    var body: some View {
        HStack(alignment: .top, spacing: rowSpacing) {
            if let cid = program.channelId {
                ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                    .frame(width: iconSize, height: iconSize)
            } else {
                Color.clear.frame(width: iconSize, height: iconSize)
            }
            VStack(alignment: .leading, spacing: 4) {
                if showName {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(program.name).font(titleFont).lineLimit(2)
                        if showNew { newBadge }
                    }
                } else if showNew { newBadge }
                let lineParts = [seasonEpisode, subtitle].compactMap { $0 }
                if !lineParts.isEmpty {
                    Text(lineParts.joined(separator: " • "))
                        .font(subtitleFont).foregroundColor(.secondary).lineLimit(2)
                }
                if let s = program.startDate {
                    let e = program.endDate ?? program.startDate?.addingTimeInterval(program.runTimeSeconds)
                    let includeDate: Bool = {
                        if let ref = referenceStart, !Calendar.current.isDate(s, inSameDayAs: ref) { return true }
                        if let e, !Calendar.current.isDate(s, inSameDayAs: e) { return true }
                        return false
                    }()
                    if let e {
                        Text(includeDate
                             ? "\(s.formatted(date: .abbreviated, time: .shortened)) - \(e.formatted(date: .abbreviated, time: .shortened))"
                             : "\(s.formatted(date: .omitted, time: .shortened)) - \(e.formatted(date: .omitted, time: .shortened))")
                            .font(captionFont).foregroundColor(.secondary)
                    } else {
                        Text(includeDate
                             ? s.formatted(date: .abbreviated, time: .shortened)
                             : s.formatted(date: .omitted, time: .shortened))
                            .font(captionFont).foregroundColor(.secondary)
                    }
                }
                if let cn = displayChannelName, !cn.isEmpty {
                    Text(cn).font(caption2Font).foregroundColor(.secondary)
                }
            }
            Spacer()
            if (program.startDate ?? .distantPast) > Date() {
                Image(systemName: "chevron.right").font(captionFont).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, rowHorizontalPadding)
        .padding(.vertical, rowVerticalPadding)
        .task(id: program.channelId) {
            await fetchMissingChannelName()
        }
    }
    
    private func fetchMissingChannelName() async {
        guard let cid = program.channelId else { return }
        if program.channelName?.isEmpty == false { return }
        if appState.channelNames[cid] != nil { return }
        
        guard !appState.serverURL.isEmpty,
              let url = URL(string: appState.serverURL)?.appendingPathComponent("/LiveTv/Channels/\(cid)") else { return }
        var req = URLRequest(url: url); req.httpMethod = "GET"
        if !appState.accessToken.isEmpty { req.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let name = obj["Name"] as? String {
                await MainActor.run {
                    appState.channelNames[cid] = name
                    self.fetchedChannelName = name
                }
            }
        } catch { }
    }
}

struct UpcomingAiringsScrollView: View {
    @ObservedObject var viewModel: ProgramViewModel
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(viewModel.displayedUpcoming) { program in
                    UpcomingProgramRow(
                        program: program,
                        referenceName: viewModel.program.name,
                        referenceStart: viewModel.program.startDate
                    )
                    .onAppear {
                        if program.id == viewModel.displayedUpcoming.last?.id {
                            Task { await viewModel.fetchNextUpcomingPage() }
                        }
                    }
                    Divider().padding(.leading, 8)
                }
                
                if viewModel.isLoadingMoreUpcoming {
                    ProgressView()
                        .padding(.vertical, 16)
                }
            }
        }
    }
}

struct RelatedProgramCard: View {
    let program: JFProgram
    let loadImages: Bool
    @EnvironmentObject private var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass: UserInterfaceSizeClass?
    #if os(iOS)
    private var isiPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    #else
    private var isiPad: Bool { false }
    #endif
    private var isMovie: Bool { program.isLikelyMovie && !program.primaryImageIsLandscape }
    private var imageWidth: CGFloat {
        #if os(tvOS)
        isMovie ? 220 : 320
        #else
        isMovie ? 120 : 220
        #endif
    }
    private var imageHeight: CGFloat {
        #if os(tvOS)
        isMovie ? 330 : 180
        #else
        isMovie ? 180 : 124
        #endif
    }
    private var titleFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .semibold)
        #else
        .caption
        #endif
    }
    private var subtitleFont: Font {
        #if os(tvOS)
        .system(size: 20)
        #else
        .caption2
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                if loadImages, let url = imageURL() {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .empty: ZStack { Color.platformSecondaryBackground; ProgressView() }
                        case .success(let img):
                            ZStack {
                                img.resizable().scaledToFill()
                                    .frame(width: imageWidth, height: imageHeight)
                                    .blur(radius: 15)
                                    .opacity(0.6)
                                    .clipped()
                                
                                img.resizable().scaledToFit()
                                    .frame(width: imageWidth, height: imageHeight)
                            }
                        case .failure: placeholder
                        @unknown default: placeholder
                        }
                    }
                } else { placeholder }
            }
            .frame(width: imageWidth, height: imageHeight)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(program.name).font(titleFont).lineLimit(2).frame(width: imageWidth, alignment: .leading)
            if let ep = program.episodeTitle, !ep.isEmpty, !isMovie {
                Text(ep).font(subtitleFont).foregroundColor(.secondary).lineLimit(1)
            }
        }
        .frame(width: imageWidth)
    }
    private var placeholder: some View {
        ZStack { Color.platformSecondaryBackground; Image(systemName: "film").foregroundColor(.secondary) }
    }
    private func imageURL() -> URL? {
        guard !appState.serverURL.isEmpty, !appState.apiKey.isEmpty else { return nil }
        let base = appState.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var comps = URLComponents(string: base + "/Items/\(program.id)/Images/Primary")
        #if os(macOS)
        let maxWidth = isMovie ? "1200" : "800"
        #elseif os(tvOS)
        let maxWidth = isMovie ? "1200" : "900"
        #elseif targetEnvironment(macCatalyst)
        let maxWidth = isMovie ? "1000" : "700"
        #else
        let maxWidth = (UIDevice.current.userInterfaceIdiom == .pad) ? "700" : (isMovie ? "600" : "600")
        #endif
        comps?.queryItems = [
            URLQueryItem(name: "maxWidth", value: maxWidth),
            URLQueryItem(name: "ApiKey", value: appState.apiKey)
        ]
        return comps?.url
    }
}

struct ProgramDetailImage: View {
    let program: JFProgram
    let refreshSeed: Int
    let preferredWidth: Int?
    @EnvironmentObject private var appState: AppState
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass: UserInterfaceSizeClass?
    #if os(iOS)
    private var isiPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    #else
    private var isiPad: Bool { false }
    #endif

    var body: some View {
        GeometryReader { geo in
            // preferredWidth (when provided) is already sized for retina by the
            // caller — don't multiply it by displayScale again, or we end up
            // requesting images several times larger than the screen can show.
            let requestedMaxWidth: Int = {
                if let pw = preferredWidth, pw > 0 { return pw }
                return max(200, Int(geo.size.width * max(displayScale, 1.0)))
            }()
            if let url = imageURL(maxWidth: requestedMaxWidth) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .empty:
                        ZStack { ProgressView() }
                            .frame(width: geo.size.width, height: geo.size.height)
                            .background(Color.platformSecondaryBackground)
                    case .success(let img):
                        ZStack {
                            img.resizable().scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height)
                                .blur(radius: 30)
                                .opacity(0.6)
                                .clipped()
                            
                            img.resizable().scaledToFit()
                                .frame(width: geo.size.width, height: geo.size.height)
                        }
                    case .failure:
                        placeholder.frame(width: geo.size.width, height: geo.size.height)
                    @unknown default:
                        placeholder.frame(width: geo.size.width, height: geo.size.height)
                    }
                }
            } else {
                placeholder.frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }
    private var placeholder: some View {
        ZStack { Image(systemName: "film").imageScale(.large).foregroundColor(.secondary) }
            .background(Color.platformSecondaryBackground)
    }
    private func imageURL(maxWidth: Int = 800) -> URL? {
        guard !appState.serverURL.isEmpty, !appState.apiKey.isEmpty else { return nil }
        let base = appState.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var comps = URLComponents(string: base + "/Items/\(program.id)/Images/Primary")
        var queryItems = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "ApiKey", value: appState.apiKey)
        ]
        // Only bust the cache when the caller explicitly asks for a refresh
        // (refreshSeed != 0). Every call site currently passes 0, so by
        // default the URL stays stable across re-renders and AsyncImage can
        // reuse its cached result instead of re-downloading the image.
        if refreshSeed != 0 {
            queryItems.append(URLQueryItem(name: "seed", value: String(refreshSeed)))
        }
        comps?.queryItems = queryItems
        return comps?.url
    }
}
