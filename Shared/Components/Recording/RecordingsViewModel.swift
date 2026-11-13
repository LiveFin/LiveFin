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
    @Published var isRecordedLoading = true
    @Published var hasDvrAccess = true
    
    static let liveOrPendingStatuses: Set<String> = ["New", "InProgress", "ConflictedOk"]
    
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
        // Kick off scheduled items (timers + series timers) and recordings concurrently.
        // Scheduled timers and series timers publish as soon as they finish,
        // allowing upcoming recordings to render immediately without waiting for the
        // potentially large past recordings library to finish downloading.
        async let scheduledFetch: Void = loadScheduledData()
        async let recordingsFetch: Void = loadRecordings()
        
        _ = await scheduledFetch
        isScheduledLoading = false
        isInitialLoad = false
        
        _ = await recordingsFetch
        isRecordedLoading = false
    }

    private func loadScheduledData() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadTimers() }
            group.addTask { await self.loadSeriesTimers() }
        }
    }

    private func loadTimers() async {
        do {
            let t = try await fetchTimers()
            let sorted = t.sorted { ($0.parsedStartDate ?? .distantFuture) < ($1.parsedStartDate ?? .distantFuture) }
            self.scheduledTimers = sorted
            
            let deadStatuses: Set<String> = ["completed", "cancelled", "canceled", "error", "conflictednotok"]
            
            self.inProgressTimers = sorted.filter {
                ($0.Status ?? "").lowercased() == "inprogress"
            }
            
            let validUpcoming = sorted.filter {
                let statusLower = ($0.Status ?? "").lowercased()
                if deadStatuses.contains(statusLower) { return false }
                if statusLower == "inprogress" { return false }
                // Only exclude if end date is clearly in the past (by more than 15 minutes)
                if let end = $0.parsedEndDate, end.addingTimeInterval(900) < Date() { return false }
                return true
            }
            
            self.upcomingTimers = validUpcoming
            self.individualProgramTimers = validUpcoming.filter {
                $0.SeriesTimerId == nil || $0.SeriesTimerId?.isEmpty == true
            }
            self.seriesEpisodeTimers = validUpcoming.filter {
                $0.SeriesTimerId != nil && !($0.SeriesTimerId!.isEmpty)
            }
        } catch is CancellationError {
            // View disappeared / rapid refresh — leave existing state alone.
        } catch {
            print("Fetch timers failed: \(error)")
        }
    }

    private func loadSeriesTimers() async {
        do {
            self.scheduledSeriesTimers = try await fetchSeriesTimers()
        } catch is CancellationError {
        } catch {
            print("Fetch series timers failed: \(error)")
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
    
    private func fetchTimers() async throws -> [JFTimer] {
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent("LiveTv/Timers") else { return [] }
        
        var request = URLRequest(url: url)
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
            
            struct JFQueryResult: Decodable {
                let Items: [JFTimer]?
                let items: [JFTimer]?
            }
            if let result = try? JSONDecoder().decode(JFQueryResult.self, from: data) {
                if let items = result.Items ?? result.items {
                    return items
                }
            }
            
            if let direct = try? JSONDecoder().decode([JFTimer].self, from: data) {
                return direct
            }
            
            return []
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled { throw CancellationError() }
            print("Failed to fetch timers: \(error)")
            return []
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
