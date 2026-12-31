//
//  RecordingsViewModel.swift
//  LiveFin
//
//  Created by KPGamingz on 7/6/26.
//

import Foundation
import SwiftUI
import Combine

@MainActor
final class RecordingsViewModel: ObservableObject {
    @Published var scheduledTimers: [JFTimer] = []
    @Published var scheduledSeriesTimers: [JFSeriesTimer] = []
    @Published var inProgressTimers: [JFTimer] = []
    @Published var upcomingTimers: [JFTimer] = []
    @Published var individualProgramTimers: [JFTimer] = []
    @Published var seriesEpisodeTimers: [JFTimer] = []
    @Published var pastRecordings: [JFItemDto] = [] // Mapped directly for MediaItemDetailView
    @Published var isInitialLoad = true
    @Published var isScheduledLoading = true
    @Published var isTimersLoading = true
    @Published var isRecordedLoading = true
    @Published var hasDvrAccess = true
    
    static let liveOrPendingStatuses: Set<String> = ["New", "InProgress", "ConflictedOk"]
    private static let deadStatusesLower: Set<String> = ["completed", "cancelled", "canceled", "error", "conflictednotok"]
    
    private struct JFLiveProgramTimerDTO: Decodable {
        let Id: String
        let Name: String?
        let EpisodeTitle: String?
        let Overview: String?
        let ChannelId: String?
        let ChannelName: String?
        let StartDate: String?
        let EndDate: String?
        let TimerId: String?
        let SeriesTimerId: String?
        let Status: String?
        let ImageTags: [String: String]?
        
        func toJFTimer(fallbackChannelName: String?) -> JFTimer? {
            guard let timerId = TimerId, !timerId.isEmpty else { return nil }
            let resolvedStatus = (Status?.isEmpty == false) ? Status! : "New"
            if RecordingsViewModel.deadStatusesLower.contains(resolvedStatus.lowercased()) {
                return nil
            }
            let resolvedChannelName = (ChannelName?.isEmpty == false) ? ChannelName : fallbackChannelName
            let programInfo: JFTimer.JFProgramInfo? = {
                if ImageTags != nil {
                    return JFTimer.JFProgramInfo(Id: Id, ImageTags: ImageTags)
                }
                return nil
            }()
            return JFTimer(
                Id: timerId,
                ProgramId: Id,
                ChannelId: ChannelId,
                Name: Name,
                Overview: Overview,
                StartDate: StartDate,
                EndDate: EndDate,
                ChannelName: resolvedChannelName,
                Status: resolvedStatus,
                PrePaddingSeconds: nil,
                PostPaddingSeconds: nil,
                SeriesTimerId: SeriesTimerId,
                ProgramInfo: programInfo
            )
        }
    }
    
    private let appState: AppState
    private var activeFetchTask: Task<Void, Never>?
    
    init(appState: AppState) {
        self.appState = appState
    }
    
    /// Public entry point. Cancels any in-flight fetch before starting a new one so
    /// a pull-to-refresh (or a rapid re-appear) can't race an older fetch and have
    /// its stale result overwrite newer/optimistic state (e.g. a just-cancelled timer
    /// reappearing because an older in-flight request finished after the cancel).
    func fetchAll() async {
        activeFetchTask?.cancel()
        let task = Task { await self.performFetchAll() }
        activeFetchTask = task
        await task.value
    }

    private func performFetchAll() async {
        if scheduledTimers.isEmpty && scheduledSeriesTimers.isEmpty {
            isScheduledLoading = true
        }
        if scheduledTimers.isEmpty {
            isTimersLoading = true
        }
        if pastRecordings.isEmpty {
            isRecordedLoading = true
        }
        
        // Kick off scheduled items (timers + series timers) and recordings concurrently.
        // Scheduled timers and series timers publish as soon as they finish,
        // allowing upcoming recordings to render immediately without waiting for the
        // potentially large past recordings library to finish downloading.
        async let scheduledFetch: Void = loadScheduledData()
        async let recordingsFetch: Void = loadRecordings()
        
        _ = await scheduledFetch
        isScheduledLoading = false
        isTimersLoading = false
        isInitialLoad = false
        
        _ = await recordingsFetch
        isRecordedLoading = false
    }

    private func loadScheduledData() async {
        let channelsWarmupTask = Task { await self.ensureChannelNamesLoaded() }
        let seriesTask = Task { try await self.fetchSeriesTimers() }
        let activeTask = Task {
            try await self.fetchFilteredTimers(
                queryItems: [URLQueryItem(name: "isActive", value: "true")],
                timeout: 15
            )
        }
        let scheduledTask = Task {
            try await self.fetchFilteredTimers(
                queryItems: [
                    URLQueryItem(name: "isActive", value: "false"),
                    URLQueryItem(name: "isScheduled", value: "true")
                ],
                timeout: 25
            )
        }
        
        defer {
            channelsWarmupTask.cancel()
            seriesTask.cancel()
            activeTask.cancel()
            scheduledTask.cancel()
        }
        
        var loadedSeriesTimers: [JFSeriesTimer] = self.scheduledSeriesTimers
        do {
            let fetchedSeries = try await seriesTask.value
            guard !Task.isCancelled else { return }
            loadedSeriesTimers = fetchedSeries
            self.scheduledSeriesTimers = fetchedSeries
            if !fetchedSeries.isEmpty {
                self.isScheduledLoading = false
            }
        } catch is CancellationError {
            return
        } catch {
            print("Fetch series timers failed: \(error)")
        }
        
        var collectedActiveTimers: [JFTimer] = []
        var activeQueryFailed = false
        do {
            collectedActiveTimers = try await activeTask.value
            guard !Task.isCancelled else { return }
            if !collectedActiveTimers.isEmpty {
                applyTimers(mergeTimerLists(primary: collectedActiveTimers, secondary: self.scheduledTimers))
                self.isScheduledLoading = false
            }
        } catch is CancellationError {
            return
        } catch {
            activeQueryFailed = true
            print("Fetch active timers failed: \(error)")
        }
        
        // Wait briefly for the filtered scheduled timers endpoint before launching the fast
        // live-program timer discovery fallback. On servers with many series occurrences,
        // /LiveTv/Timers can take several seconds or time out due to per-timer SQLite lookups.
        enum ScheduledRaceOutcome {
            case finished(Result<[JFTimer], Error>)
            case graceElapsed
        }
        
        let raceOutcome: ScheduledRaceOutcome = await withTaskGroup(of: ScheduledRaceOutcome.self) { group in
            group.addTask {
                do {
                    let items = try await scheduledTask.value
                    return .finished(.success(items))
                } catch {
                    return .finished(.failure(error))
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 850_000_000)
                return .graceElapsed
            }
            let first = await group.next() ?? .graceElapsed
            group.cancelAll()
            return first
        }
        
        guard !Task.isCancelled else { return }
        _ = await channelsWarmupTask.value
        guard !Task.isCancelled else { return }
        
        switch raceOutcome {
        case .finished(.success(let scheduledItems)):
            // Note: Jellyfin's isScheduled=true only matches Status == New and omits ConflictedOk.
            // If scheduledItems came back empty while series rules exist (or active query failed),
            // verify via fast live program queries as well.
            if scheduledItems.isEmpty && (!loadedSeriesTimers.isEmpty || activeQueryFailed) {
                let fallbackItems = await fetchTimersViaLivePrograms(seriesTimers: loadedSeriesTimers)
                guard !Task.isCancelled else { return }
                let combined = mergeTimerLists(primary: collectedActiveTimers + scheduledItems, secondary: fallbackItems)
                applyTimers(combined)
            } else {
                applyTimers(mergeTimerLists(primary: collectedActiveTimers + scheduledItems, secondary: []))
            }
            self.isTimersLoading = false
            self.isScheduledLoading = false
            
        case .finished(.failure(let error)):
            if error is CancellationError { return }
            print("Filtered scheduled timers failed, falling back to live EPG program discovery: \(error)")
            let fallbackItems = await fetchTimersViaLivePrograms(seriesTimers: loadedSeriesTimers)
            guard !Task.isCancelled else { return }
            applyTimers(mergeTimerLists(primary: collectedActiveTimers, secondary: fallbackItems))
            self.isTimersLoading = false
            self.isScheduledLoading = false
            
        case .graceElapsed:
            // Launch fast live EPG program discovery immediately so upcoming recordings render in ~1s
            // while the authoritative /LiveTv/Timers?isActive=false&isScheduled=true finishes or times out.
            let fallbackItems = await fetchTimersViaLivePrograms(seriesTimers: loadedSeriesTimers)
            guard !Task.isCancelled else { return }
            applyTimers(mergeTimerLists(primary: collectedActiveTimers, secondary: fallbackItems))
            self.isTimersLoading = false
            self.isScheduledLoading = false
            
            do {
                let authoritativeScheduled = try await scheduledTask.value
                guard !Task.isCancelled else { return }
                if !authoritativeScheduled.isEmpty || fallbackItems.isEmpty {
                    let merged = mergeTimerLists(
                        primary: collectedActiveTimers + authoritativeScheduled,
                        secondary: fallbackItems
                    )
                    applyTimers(merged)
                }
            } catch is CancellationError {
                return
            } catch {
                print("Authoritative scheduled timers timed out after fallback succeeded: \(error)")
            }
        }
    }

    private func mergeTimerLists(primary: [JFTimer], secondary: [JFTimer]) -> [JFTimer] {
        var byId: [String: JFTimer] = [:]
        var orderedIds: [String] = []
        
        for timer in primary + secondary {
            let enriched = enrichTimerChannelName(timer)
            if let existing = byId[enriched.Id] {
                // Keep existing primary entry, backfilling ChannelName if missing
                if (existing.ChannelName == nil || existing.ChannelName?.isEmpty == true),
                   let fallbackName = enriched.ChannelName, !fallbackName.isEmpty {
                    byId[enriched.Id] = existing.withFallbackChannelName(fallbackName)
                }
            } else {
                byId[enriched.Id] = enriched
                orderedIds.append(enriched.Id)
            }
        }
        return orderedIds.compactMap { byId[$0] }
    }

    private func enrichTimerChannelName(_ timer: JFTimer) -> JFTimer {
        if let existing = timer.ChannelName, !existing.isEmpty {
            return timer
        }
        guard let cid = timer.ChannelId, let mapped = appState.channelNames[cid], !mapped.isEmpty else {
            return timer
        }
        return timer.withFallbackChannelName(mapped)
    }

    private func applyTimers(_ timers: [JFTimer]) {
        let enriched = timers.map { enrichTimerChannelName($0) }
        let sorted = enriched.sorted { ($0.parsedStartDate ?? .distantFuture) < ($1.parsedStartDate ?? .distantFuture) }
        self.scheduledTimers = sorted
        
        self.inProgressTimers = sorted.filter {
            ($0.Status ?? "").lowercased() == "inprogress"
        }
        
        let now = Date()
        let validUpcoming = sorted.filter {
            let statusLower = ($0.Status ?? "").lowercased()
            if Self.deadStatusesLower.contains(statusLower) { return false }
            if statusLower == "inprogress" { return false }
            // Only exclude if end date is clearly in the past (by more than 15 minutes)
            if let end = $0.parsedEndDate, end.addingTimeInterval(900) < now { return false }
            return true
        }
        
        self.upcomingTimers = validUpcoming
        self.individualProgramTimers = validUpcoming.filter {
            $0.SeriesTimerId == nil || $0.SeriesTimerId?.isEmpty == true
        }
        self.seriesEpisodeTimers = validUpcoming.filter {
            if let sid = $0.SeriesTimerId { return !sid.isEmpty }
            return false
        }
    }

    private func loadRecordings() async {
        do {
            self.pastRecordings = try await fetchRecordings()
        } catch is CancellationError {
        } catch {
            print("Fetch recordings failed: \(error)")
        }
    }
    
    private func ensureChannelNamesLoaded() async {
        guard appState.channelNames.isEmpty else { return }
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let base = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Channels") else { return }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        var items: [URLQueryItem] = [
            URLQueryItem(name: "enableImages", value: "false"),
            URLQueryItem(name: "enableUserData", value: "false"),
            URLQueryItem(name: "enableTotalRecordCount", value: "false")
        ]
        if !appState.userID.isEmpty {
            items.append(URLQueryItem(name: "userId", value: appState.userID))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        if !appState.accessToken.isEmpty {
            request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        }
        
        struct ChannelSummary: Decodable {
            let Id: String
            let Name: String?
        }
        struct ChannelQueryResult: Decodable {
            let Items: [ChannelSummary]?
        }
        
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(ChannelQueryResult.self, from: data),
              let list = decoded.Items else {
            return
        }
        
        var map = appState.channelNames
        for ch in list {
            if let name = ch.Name, !name.isEmpty {
                map[ch.Id] = name
            }
        }
        if !map.isEmpty {
            appState.channelNames = map
        }
    }
    
    private func fetchFilteredTimers(queryItems: [URLQueryItem], timeout: TimeInterval) async throws -> [JFTimer] {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let baseUrl = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Timers") else { return [] }
        
        var comps = URLComponents(url: baseUrl, resolvingAgainstBaseURL: false)
        if !queryItems.isEmpty {
            comps?.queryItems = queryItems
        }
        guard let url = comps?.url else { return [] }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        if !appState.accessToken.isEmpty {
            request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        }
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                    self.hasDvrAccess = false
                    return []
                }
                guard (200...299).contains(httpResponse.statusCode) else {
                    throw URLError(.badServerResponse)
                }
            }
            
            struct JFQueryResult: Decodable {
                let Items: [LossyDecodableElement<JFTimer>]?
                let items: [LossyDecodableElement<JFTimer>]?
            }
            if let result = try? JSONDecoder().decode(JFQueryResult.self, from: data),
               let items = result.Items ?? result.items {
                return items.compactMap(\.value)
            }
            
            if let direct = try? JSONDecoder().decode([LossyDecodableElement<JFTimer>].self, from: data) {
                return direct.compactMap(\.value)
            }
            
            return []
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                throw CancellationError()
            }
            throw error
        }
    }
    
    /// Fast fallback discovery of live/scheduled timers via `/LiveTv/Programs` (and per-series `/LiveTv/Timers?seriesTimerId=...`).
    /// Jellyfin's `/LiveTv/Programs` attaches `TimerId` and `Status` in RAM (`AddRecordingInfo`) on bounded SQLite queries,
    /// avoiding the full-table per-timer SQLite scan that causes `/LiveTv/Timers` to time out on large DVR/IPTV setups.
    private func fetchTimersViaLivePrograms(seriesTimers: [JFSeriesTimer]) async -> [JFTimer] {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        let token = appState.accessToken
        let userId = appState.userID
        let channelNameSnapshot = appState.channelNames
        
        @Sendable func queryLivePrograms(extraQuery: [URLQueryItem], limit: Int, timeout: TimeInterval = 10) async -> [JFTimer] {
            guard let base = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Programs") else { return [] }
            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            var items: [URLQueryItem] = [
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "enableImages", value: "false"),
                URLQueryItem(name: "enableUserData", value: "false"),
                URLQueryItem(name: "enableTotalRecordCount", value: "false"),
                URLQueryItem(name: "sortBy", value: "StartDate"),
                URLQueryItem(name: "sortOrder", value: "Ascending"),
                URLQueryItem(name: "fields", value: "Overview,ChannelInfo,ImageTags")
            ]
            if !userId.isEmpty {
                items.append(URLQueryItem(name: "userId", value: userId))
            }
            items.append(contentsOf: extraQuery)
            comps?.queryItems = items
            guard let url = comps?.url else { return [] }
            
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = timeout
            if !token.isEmpty {
                request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
            }
            
            struct Response: Decodable {
                let Items: [LossyDecodableElement<JFLiveProgramTimerDTO>]?
            }
            
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let decoded = try? JSONDecoder().decode(Response.self, from: data),
                  let rawItems = decoded.Items else {
                return []
            }
            
            return rawItems.compactMap { wrapper -> JFTimer? in
                guard let dto = wrapper.value else { return nil }
                let fallbackChannel = dto.ChannelId.flatMap { channelNameSnapshot[$0] }
                return dto.toJFTimer(fallbackChannelName: fallbackChannel)
            }
        }
        
        @Sendable func querySeriesTimersEndpoint(seriesTimerId: String, timeout: TimeInterval = 6) async -> [JFTimer] {
            guard let base = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Timers") else { return [] }
            var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
            comps?.queryItems = [
                URLQueryItem(name: "seriesTimerId", value: seriesTimerId),
                URLQueryItem(name: "isScheduled", value: "true")
            ]
            guard let url = comps?.url else { return [] }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = timeout
            if !token.isEmpty {
                request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
            }
            struct Response: Decodable {
                let Items: [LossyDecodableElement<JFTimer>]?
            }
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let decoded = try? JSONDecoder().decode(Response.self, from: data),
                  let items = decoded.Items else {
                return []
            }
            return items.compactMap(\.value)
        }
        
        return await withTaskGroup(of: [JFTimer].self) { group in
            // 1. Currently airing programs across channels (captures InProgress & airing scheduled timers)
            group.addTask {
                await queryLivePrograms(
                    extraQuery: [URLQueryItem(name: "isAiring", value: "true")],
                    limit: 400
                )
            }
            // 2. Next upcoming programs across channels (captures near-term single & series timers)
            group.addTask {
                await queryLivePrograms(
                    extraQuery: [URLQueryItem(name: "hasAired", value: "false")],
                    limit: 400
                )
            }
            // 3. Upcoming movies across the guide (captures scheduled movies even days ahead)
            group.addTask {
                await queryLivePrograms(
                    extraQuery: [
                        URLQueryItem(name: "hasAired", value: "false"),
                        URLQueryItem(name: "isMovie", value: "true")
                    ],
                    limit: 250
                )
            }
            // 4. Upcoming sports across the guide
            group.addTask {
                await queryLivePrograms(
                    extraQuery: [
                        URLQueryItem(name: "hasAired", value: "false"),
                        URLQueryItem(name: "isSports", value: "true")
                    ],
                    limit: 200
                )
            }
            // 5. Per-SeriesTimer upcoming episodes
            for seriesTimer in seriesTimers {
                let stId = seriesTimer.Id
                let stChannelId = seriesTimer.ChannelId
                group.addTask {
                    let bySeriesId = await queryLivePrograms(
                        extraQuery: [
                            URLQueryItem(name: "seriesTimerId", value: stId),
                            URLQueryItem(name: "hasAired", value: "false")
                        ],
                        limit: 35
                    )
                    if !bySeriesId.isEmpty {
                        return bySeriesId
                    }
                    // Fallback when XMLTV guide lacks ExternalSeriesId: query timers scoped to this single seriesTimerId
                    // (fast for series rules with modest occurrence counts) and/or the series timer's channel.
                    async let scopedTimers = querySeriesTimersEndpoint(seriesTimerId: stId, timeout: 6)
                    async let channelPrograms: [JFTimer] = {
                        guard let cid = stChannelId, !cid.isEmpty else { return [] }
                        return await queryLivePrograms(
                            extraQuery: [
                                URLQueryItem(name: "channelIds", value: cid),
                                URLQueryItem(name: "hasAired", value: "false")
                            ],
                            limit: 100
                        )
                    }()
                    return await scopedTimers + channelPrograms
                }
            }
            
            var seen = Set<String>()
            var combined: [JFTimer] = []
            for await batch in group {
                for timer in batch {
                    if seen.insert(timer.Id).inserted {
                        combined.append(timer)
                    }
                }
            }
            return combined
        }
    }
    
    private func fetchSeriesTimers() async throws -> [JFSeriesTimer] {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/SeriesTimers") else { return [] }
        
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // Request ImageTags along with other fields
        comps?.queryItems = [URLQueryItem(name: "Fields", value: "SeriesId,ProgramId,Overview,ImageTags")]
        
        guard let requestUrl = comps?.url else { return [] }
        var request = URLRequest(url: requestUrl)
        request.httpMethod = "GET"
        if !appState.accessToken.isEmpty { request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                    Task { @MainActor in self.hasDvrAccess = false }
                    return []
                }
            }
            
            struct JFQueryResult<T: Codable>: Codable { let Items: [T] }
            let parsed = try JSONDecoder().decode(JFQueryResult<JFSeriesTimer>.self, from: data)
            return parsed.Items
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled { throw CancellationError() }
            print("Failed to fetch series timers: \(error)")
            return []
        }
    }
    
    private func fetchRecordings() async throws -> [JFItemDto] {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Recordings") else { return [] }
        
        // Request SeriesId so the DestinationWrapper correctly routes to the Show page!
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "Fields", value: "SeriesId,Overview,ImageTags")]
        guard let requestUrl = comps?.url else { return [] }
        
        var request = URLRequest(url: requestUrl)
        request.httpMethod = "GET"
        if !appState.accessToken.isEmpty { request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                    Task { @MainActor in self.hasDvrAccess = false }
                    return []
                }
            }
            
            struct ItemsResponse: Decodable { let Items: [JFItemDto] }
            let parsed = try JSONDecoder().decode(ItemsResponse.self, from: data)
            return parsed.Items
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled { throw CancellationError() }
            print("Failed to fetch recordings: \(error)")
            return []
        }
    }
    
    func cancelTimer(id: String) async {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Timers/\(id)") else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !appState.accessToken.isEmpty { request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
        
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
                // Instantly remove it from the UI upon success
                self.scheduledTimers.removeAll { $0.Id == id }
                self.inProgressTimers.removeAll { $0.Id == id }
                self.upcomingTimers.removeAll { $0.Id == id }
                self.individualProgramTimers.removeAll { $0.Id == id }
                self.seriesEpisodeTimers.removeAll { $0.Id == id }
                Task { await JellyfinTimerCache.shared.clearCache() }
            }
        } catch {
            print("Failed to cancel timer: \(error)")
        }
    }
    
    func cancelSeriesTimer(id: String) async {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/SeriesTimers/\(id)") else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !appState.accessToken.isEmpty { request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
        
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
                self.scheduledSeriesTimers.removeAll { $0.Id == id }
                self.scheduledTimers.removeAll { $0.SeriesTimerId == id }
                self.upcomingTimers.removeAll { $0.SeriesTimerId == id }
                self.seriesEpisodeTimers.removeAll { $0.SeriesTimerId == id }
                Task { await JellyfinTimerCache.shared.clearCache() }
            }
        } catch {
            print("Failed to cancel series timer: \(error)")
        }
    }
    
    func deleteRecording(id: String) async {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Recordings/\(id)") else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !appState.accessToken.isEmpty { request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token") }
        
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) {
                self.pastRecordings.removeAll { $0.Id == id }
            }
        } catch {
            print("Failed to delete recording: \(error)")
        }
    }
}
