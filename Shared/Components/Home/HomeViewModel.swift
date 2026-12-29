//
//  HomeViewModel.swift
//  LiveFin
//
//  Created by KPGamingz on 7/18/26.
//

//
//  HomeViewModel.swift
//  LiveFin
//
//  Extracted from HomeView.swift so it can be shared with the tvOS target
//  without pulling in iOS-only view code (HomeView's body calls ToolbarView(),
//  which hasn't been reviewed for tvOS compatibility).
//
//  IMPORTANT: after adding this file, delete the "MARK: - ViewModel" and
//  "MARK: - Models" sections (HomeViewModel, JFChannel, and its extension)
//  from HomeView.swift — leave only the HomeView struct there. Having the
//  same type defined in two files in the same (iOS) target is a compile
//  error ("invalid redeclaration").
//

import SwiftUI
import Foundation
import Combine

// MARK: - ViewModel

final class HomeViewModel: ObservableObject {
    @Published var onNow: [JFProgram] = []
    @Published var shows: [JFProgram] = []
    @Published var movies: [JFProgram] = []
    @Published var news: [JFProgram] = []
    @Published var sports: [JFProgram] = []
    @Published var kids: [JFProgram] = []
    @Published var channelNames: [String: String] = [:]
    @Published var channels: [JFChannel] = []
    
    // Core Library Sections
    @Published var continueWatching: [JFItemDto] = []
    @Published var upNext: [JFItemDto] = []
    @Published var recentlyAdded: [JFItemDto] = []
    
    @Published var isLoading: Bool = false
    @Published var isOffline: Bool = false
    @Published var lastSuccessfulFetch: Date? = nil

    private let iso = ISO8601DateFormatter()
    private let debugLog = true
    private let cacheDuration: TimeInterval = 60
    private var currentRefreshTask: Task<Void, Never>? = nil

    init() {
        iso.formatOptions = [.withInternetDateTime]
    }

    func channelName(for id: String?) -> String? {
        guard let id = id else { return nil }
        return channelNames[id]
    }

    enum FilterKind { case shows, movies, news, sports, kids }

    static func isSportsContent(_ program: JFProgram) -> Bool {
        SportsMatchEngine.shared.isSportsContent(
            title: program.name,
            subtitle: program.episodeTitle,
            channelName: program.channelName,
            genres: program.genres
        )
    }

    static func isEligibleForSportsSection(
        _ program: JFProgram,
        resolvedChannelName: String?
    ) -> Bool {
        SportsMatchEngine.shared.isSportsContent(
            title: program.name,
            subtitle: program.episodeTitle,
            channelName: resolvedChannelName ?? program.channelName,
            genres: program.genres
        )
    }

    @MainActor
    func refresh(appState: AppState, force: Bool = false) async {
        guard !appState.serverURL.isEmpty else { return }
        if !force, let last = lastSuccessfulFetch, Date().timeIntervalSince(last) < cacheDuration {
            if debugLog { print("HomeView: skipping refresh (cached)") }
            return
        }
        currentRefreshTask?.cancel()
        let task = Task {
            await performRefreshWork(appState: appState, force: force)
        }
        currentRefreshTask = task
        await task.value
    }

    @MainActor
    private func performRefreshWork(appState: AppState, force: Bool) async {
        guard !Task.isCancelled else { return }
        
        let isInitialLoad = self.channels.isEmpty && self.onNow.isEmpty && self.shows.isEmpty && self.movies.isEmpty && self.continueWatching.isEmpty
        if isInitialLoad {
            isLoading = true
        }
        
        if debugLog { print("HomeView.refresh start force=\(force)") }
        defer { isLoading = false; if debugLog { print("HomeView.refresh end") } }

        async let namesA   = fetchChannelNames(appState: appState)
        async let chansA   = fetchChannels(appState: appState)
        async let onNowA   = fetchOnNow(appState: appState)
        async let showsA   = fetchCategory(appState: appState, filter: .shows)
        async let moviesA  = fetchCategory(appState: appState, filter: .movies)
        async let newsA    = fetchCategory(appState: appState, filter: .news)
        async let sportsA  = fetchCategory(appState: appState, filter: .sports)
        async let kidsA    = fetchCategory(appState: appState, filter: .kids)
        
        async let continueWatchingA = fetchContinueWatching(appState: appState)
        async let upNextA           = fetchUpNext(appState: appState)
        async let recentlyAddedA    = fetchRecentlyAdded(appState: appState)
        async let seriesTimersA: Void = appState.fetchSeriesTimers()

        let (names, channels, onNow, shows, movies, news, sports, kids, continueWatching, upNext, recentlyAdded, _) = await (namesA, chansA, onNowA, showsA, moviesA, newsA, sportsA, kidsA, continueWatchingA, upNextA, recentlyAddedA, seriesTimersA)

        guard !Task.isCancelled else { if debugLog { print("HomeView.refresh cancelled after fetch") }; return }
        
        // Detect offline/error state if essential fetches all returned nil
        let offlineCheck = (channels == nil && onNow == nil && continueWatching == nil && recentlyAdded == nil)
        self.isOffline = offlineCheck

        if let names = names, let channels = channels {
            self.channelNames = names
            self.channels = channels
        }

        func ensureChannelNames(_ programs: [JFProgram]) -> [JFProgram] {
            programs.map { p in
                if let name = p.channelName, !name.isEmpty { return p }
                if let cid = p.channelId {
                    if let cached = self.channelNames[cid], !cached.isEmpty { return JFProgram(copying: p, channelName: cached) }
                    if let ch = self.channels.first(where: { $0.id == cid }) { return JFProgram(copying: p, channelName: ch.name) }
                }
                return p
            }
        }
        
        if let onNow = onNow { self.onNow = ensureChannelNames(onNow) }
        if let shows = shows { self.shows = ensureChannelNames(shows) }
        if let movies = movies { self.movies = ensureChannelNames(movies) }
        if let news = news { self.news = ensureChannelNames(news) }
        if let sports = sports { self.sports = ensureChannelNames(sports) }
        if let kids = kids { self.kids = ensureChannelNames(kids) }
        
        if let continueWatching = continueWatching { self.continueWatching = continueWatching }
        if let upNext = upNext { self.upNext = upNext }
        if let recentlyAdded = recentlyAdded { self.recentlyAdded = recentlyAdded }

        if !offlineCheck {
            self.lastSuccessfulFetch = Date()
            #if os(tvOS)
            appState.syncTopShelfSession()
            TopShelfSyncStore.syncOnNowPrograms(self.onNow, channels: self.channels)
            #endif
        }
    }

    // MARK: - Private Fetch Helpers

    private func fetchChannelNames(appState: AppState) async -> [String: String]? {
        do {
            guard let base = URL(string: appState.serverURL)?.appendingPathComponent("/LiveTv/Channels") else { return nil }
            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            comps?.queryItems = [URLQueryItem(name: "Limit", value: "1000"), URLQueryItem(name: "StartIndex", value: "0")]
            var req = URLRequest(url: comps?.url ?? base)
            req.httpMethod = "GET"
            if !appState.accessToken.isEmpty { req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            var map: [String: String] = [:]
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let items = obj["Items"] as? [[String: Any]] {
                for item in items { if let id = item["Id"] as? String, let name = item["Name"] as? String { map[id] = name } }
            } else if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                for item in arr { if let id = item["Id"] as? String, let name = item["Name"] as? String { map[id] = name } }
            }
            return map
        } catch {
            print("HomeView: fetchChannelNames error: \(error.localizedDescription)")
            return nil
        }
    }

    private func fetchChannels(appState: AppState) async -> [JFChannel]? {
        do {
            guard let base = URL(string: appState.serverURL)?.appendingPathComponent("/LiveTv/Channels") else { return nil }
            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            comps?.queryItems = [
                URLQueryItem(name: "Limit", value: "1000"),
                URLQueryItem(name: "StartIndex", value: "0"),
                URLQueryItem(name: "EnableUserData", value: "true"),
                URLQueryItem(name: "userId", value: appState.userID)
            ]
            var req = URLRequest(url: comps?.url ?? base)
            req.httpMethod = "GET"
            if !appState.accessToken.isEmpty { req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            var list: [JFChannel] = []
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let items = obj["Items"] as? [[String: Any]] {
                for item in items { if let ch = JFChannel(json: item) { list.append(ch) } }
            } else if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                for item in arr { if let ch = JFChannel(json: item) { list.append(ch) } }
            }
            return list.sorted(by: channelLessThan)
        } catch {
            print("HomeView: fetchChannels error: \(error.localizedDescription)")
            return nil
        }
    }

    private func fetchOnNow(appState: AppState) async -> [JFProgram]? {
        do {
            guard let base = URL(string: appState.serverURL)?.appendingPathComponent("/LiveTv/Programs") else { return nil }
            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            var q: [URLQueryItem] = [
                URLQueryItem(name: "IsAiring", value: "true"),
                URLQueryItem(name: "Limit", value: "1000"),
                URLQueryItem(name: "fields", value: "Overview,OfficialRating,Genres,SeriesName,EpisodeTitle,RunTimeTicks,ParentIndexNumber,IndexNumber,TimerId,SeriesTimerId,IsRepeat,IsPremiere,IsNew,PrimaryImageAspectRatio")
            ]
            if !appState.userID.isEmpty { q.append(URLQueryItem(name: "userId", value: appState.userID)) }
            comps?.queryItems = q
            guard let url = comps?.url else { return nil }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            if !appState.accessToken.isEmpty { req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let now = Date()
            let items = parsePrograms(data: data).filter { notEnded($0, now: now) }
            return items.sorted { a, b in
                let la = a.startDate ?? Date.distantFuture
                let lb = b.startDate ?? Date.distantFuture
                if la == lb {
                    let ca = a.channelName ?? channelName(for: a.channelId) ?? ""
                    let cb = b.channelName ?? channelName(for: b.channelId) ?? ""
                    return ca.localizedCaseInsensitiveCompare(cb) == .orderedAscending
                }
                return la < lb
            }
        } catch {
            print("HomeView: fetchOnNow error: \(error.localizedDescription)")
            return nil
        }
    }

    private func fetchCategory(appState: AppState, filter: FilterKind) async -> [JFProgram]? {
        do {
            guard let base = URL(string: appState.serverURL)?.appendingPathComponent("/LiveTv/Programs") else { return nil }
            let now = Date()
            let end = now.addingTimeInterval(72 * 3600)

            func filterParam(into q: inout [URLQueryItem]) {
                switch filter {
                case .shows:  q.append(URLQueryItem(name: "IsSeries", value: "true"))
                case .movies: q.append(URLQueryItem(name: "IsMovie",  value: "true"))
                case .news:   q.append(URLQueryItem(name: "IsNews",   value: "true"))
                case .sports: q.append(URLQueryItem(name: "IsSports", value: "true"))
                case .kids:   q.append(URLQueryItem(name: "IsKids",   value: "true"))
                }
            }

            var q: [URLQueryItem] = [
                URLQueryItem(name: "minEndDate",   value: iso.string(from: now)),
                URLQueryItem(name: "maxStartDate", value: iso.string(from: end)),
                URLQueryItem(name: "Limit",        value: "2000"),
                URLQueryItem(name: "fields",       value: "Overview,OfficialRating,Genres,SeriesName,EpisodeTitle,RunTimeTicks,ParentIndexNumber,IndexNumber,TimerId,SeriesTimerId,IsRepeat,IsPremiere,IsNew,PrimaryImageAspectRatio")
            ]
            filterParam(into: &q)
            if !appState.userID.isEmpty { q.append(URLQueryItem(name: "userId", value: appState.userID)) }

            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            comps?.queryItems = q
            guard let url = comps?.url else { return nil }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            if !appState.accessToken.isEmpty { req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            var items = parsePrograms(data: data).filter { notEnded($0, now: Date()) }
            if debugLog { print("HomeView: fetchCategory raw count (\(filter)): \(items.count)") }

            if items.isEmpty {
                var qUtc: [URLQueryItem] = [
                    URLQueryItem(name: "minEndDate",   value: iso.string(from: now)),
                    URLQueryItem(name: "maxStartDate", value: iso.string(from: end)),
                    URLQueryItem(name: "Limit",        value: "2000"),
                    URLQueryItem(name: "fields",       value: "Overview,OfficialRating,Genres,SeriesName,EpisodeTitle,RunTimeTicks,ParentIndexNumber,IndexNumber,TimerId,SeriesTimerId,IsRepeat,IsPremiere,IsNew,PrimaryImageAspectRatio")
                ]
                filterParam(into: &qUtc)
                if !appState.userID.isEmpty { qUtc.append(URLQueryItem(name: "userId", value: appState.userID)) }
                var compsUtc = URLComponents(url: base, resolvingAgainstBaseURL: false)
                compsUtc?.queryItems = qUtc
                if let urlUtc = compsUtc?.url {
                    var reqUtc = URLRequest(url: urlUtc)
                    reqUtc.httpMethod = "GET"
                    if !appState.accessToken.isEmpty { reqUtc.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
                    let (dataUtc, respUtc) = try await URLSession.shared.data(for: reqUtc)
                    if let httpUtc = respUtc as? HTTPURLResponse, httpUtc.statusCode == 200 {
                        items = parsePrograms(data: dataUtc).filter { notEnded($0, now: Date()) }
                        if debugLog { print("HomeView: fetchCategory UTC count (\(filter)): \(items.count)") }
                    }
                }
            }

            // Deduplicate programs cleanly per category
            var uniquePrograms: [JFProgram] = []
            var seenTitles: Set<String> = []
            
            for item in items {
                // News: Filter out documentaries completely
                if filter == .news {
                    let isDoc = (item.genres ?? []).contains { g in
                        let gl = g.lowercased()
                        return gl.contains("documentary") || gl.contains("docuseries") || gl.contains("docudrama")
                    } || item.name.localizedCaseInsensitiveContains("documentary")
                      || (item.overview?.localizedCaseInsensitiveContains("documentary") == true)
                    if isDoc { continue }
                }

                let titleKey: String
                switch filter {
                case .shows:
                    titleKey = item.seriesName ?? item.name
                case .movies:
                    titleKey = item.name
                case .news:
                    titleKey = (item.channelName ?? "") + "_" + item.name
                case .sports:
                    titleKey = item.id
                case .kids:
                    titleKey = item.seriesName ?? item.name
                }

                if !seenTitles.contains(titleKey) {
                    seenTitles.insert(titleKey)
                    uniquePrograms.append(item)
                }
            }

            return uniquePrograms.sorted { a, b in
                let la = a.startDate ?? Date.distantFuture
                let lb = b.startDate ?? Date.distantFuture
                if la == lb {
                    let ca = a.channelName ?? channelName(for: a.channelId) ?? ""
                    let cb = b.channelName ?? channelName(for: b.channelId) ?? ""
                    return ca.localizedCaseInsensitiveCompare(cb) == .orderedAscending
                }
                return la < lb
            }
        } catch {
            print("HomeView: fetchCategory error: \(error.localizedDescription)")
            return nil
        }
    }

    private func fetchContinueWatching(appState: AppState) async -> [JFItemDto]? {
        guard !appState.serverURL.isEmpty, !appState.accessToken.isEmpty, !appState.userID.isEmpty else { return nil }
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: "\(base)/Users/\(appState.userID)/Items/Resume?limit=12&fields=Overview,ImageTags,BackdropImageTags,Genres,ProductionYear,OfficialRating,UserData,RunTimeTicks,SeriesName,SeriesId") else { return nil }
        
        var request = URLRequest(url: url)
        request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else { return nil }
            
            struct ItemsResponse: Decodable { let Items: [JFItemDto] }
            let decoded = try JSONDecoder().decode(ItemsResponse.self, from: data)
            return decoded.Items
        } catch {
            print("HomeViewModel: fetchContinueWatching error: \(error)")
            return nil
        }
    }

    private func fetchUpNext(appState: AppState) async -> [JFItemDto]? {
        guard !appState.serverURL.isEmpty, !appState.accessToken.isEmpty, !appState.userID.isEmpty else { return nil }
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: "\(base)/Shows/NextUp?userId=\(appState.userID)&limit=12&fields=Overview,ImageTags,BackdropImageTags,Genres,ProductionYear,OfficialRating,UserData,RunTimeTicks,SeriesName,SeriesId") else { return nil }
        
        var request = URLRequest(url: url)
        request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else { return nil }
            
            struct ItemsResponse: Decodable { let Items: [JFItemDto] }
            let decoded = try JSONDecoder().decode(ItemsResponse.self, from: data)
            return decoded.Items
        } catch {
            print("HomeViewModel: fetchUpNext error: \(error)")
            return nil
        }
    }

    private func fetchRecentlyAdded(appState: AppState) async -> [JFItemDto]? {
        guard !appState.serverURL.isEmpty, !appState.accessToken.isEmpty, !appState.userID.isEmpty else { return nil }
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: "\(base)/Users/\(appState.userID)/Items?sortBy=DateCreated&sortOrder=Descending&recursive=true&limit=25&includeItemTypes=Movie,Series&fields=Overview,ImageTags,BackdropImageTags,Genres,ProductionYear,OfficialRating,UserData,RunTimeTicks,SeriesName,SeriesId") else { return nil }
        
        var request = URLRequest(url: url)
        request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else { return nil }
            
            struct ItemsResponse: Decodable { let Items: [JFItemDto] }
            let decoded = try JSONDecoder().decode(ItemsResponse.self, from: data)
            return decoded.Items
        } catch {
            print("HomeViewModel: fetchRecentlyAdded error: \(error)")
            return nil
        }
    }

    private func notEnded(_ p: JFProgram, now: Date) -> Bool {
        if let end = p.endDate { return end > now }
        if let start = p.startDate, let ticks = p.runTimeTicks {
            return start.addingTimeInterval(TimeInterval(Double(ticks) / 10_000_000.0)) > now
        }
        return true
    }

    private func parsePrograms(data: Data) -> [JFProgram] {
        if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            return arr.compactMap { JFProgram(json: $0) }
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let arr = obj["Items"] as? [[String: Any]] {
            return arr.compactMap { JFProgram(json: $0) }
        }
        return []
    }
}

// MARK: - Models

struct JFChannel: Identifiable, Hashable {
    let id: String
    let name: String
    let number: String?
    let isFavorite: Bool
    
    init(id: String, name: String, number: String? = nil, isFavorite: Bool = false) {
        self.id = id
        self.name = name
        self.number = number
        self.isFavorite = isFavorite
    }

    init?(json: [String: Any]) {
        guard let id = json["Id"] as? String else { return nil }
        self.id = id
        self.name = (json["Name"] as? String) ?? "Channel"
        self.number = (json["ChannelNumber"] as? String) ?? (json["Number"] as? String)
        if let userData = json["UserData"] as? [String: Any], let isFav = userData["IsFavorite"] as? Bool {
            self.isFavorite = isFav
        } else {
            self.isFavorite = false
        }
    }
}

extension JFChannel {
    func asLiveDto(baseURL: String) -> LiveTvChannelDto {
        LiveTvChannelDto(id: id, name: name, number: number, startDate: nil, endDate: nil, baseURL: baseURL, userData: UserDataDto(isFavorite: isFavorite))
    }
}

extension LiveTvChannelDto {
    var asJFChannel: JFChannel {
        JFChannel(id: id, name: name ?? "Channel", number: number, isFavorite: userData?.isFavorite ?? false)
    }
}

// MARK: - Natural Channel Sort

extension JFChannel: Comparable {
    public static func < (a: JFChannel, b: JFChannel) -> Bool {
        if a.isFavorite != b.isFavorite { return a.isFavorite }
        let aNum = a.number ?? ""
        let bNum = b.number ?? ""
        let aHas = !aNum.isEmpty
        let bHas = !bNum.isEmpty
        if aHas != bHas { return aHas }
        if aHas && bHas {
            let ac = numericComponents(aNum)
            let bc = numericComponents(bNum)
            if ac != bc { return ac.lexicographicallyPrecedes(bc) }
        }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    private static func numericComponents(_ number: String?) -> [Int] {
        guard let number, !number.isEmpty else { return [Int.max] }
        let parts = number.split { !$0.isNumber }
        if parts.isEmpty { return [Int.max] }
        return parts.map { Int($0) ?? Int.max }
    }
}

func channelLessThan(_ a: JFChannel, _ b: JFChannel) -> Bool {
    a < b
}
