//
//  DownloadsView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/23/26.
//

import SwiftUI
import Combine
import AVKit

#if os(iOS)

struct DownloadedItem: Codable, Identifiable {
    let id: String // Item ID
    let title: String
    let type: String // Movie, Episode
    let seriesName: String?
    var seriesId: String?
    var seasonId: String?
    var seasonNumber: Int?
    var episodeNumber: Int?
    var overview: String?
    let localVideoFilename: String
    var localImageFilename: String? // Episode/movie thumbnail
    var localSeriesImageFilename: String? // Show's thumb image
    var playbackPositionTicks: Int64
    var runtimeTicks: Int64?
    var isPlayed: Bool
    var needsServerSync: Bool
    let sizeInBytes: Int64
    let downloadDate: Date

    var isEpisode: Bool {
        type.caseInsensitiveCompare("Episode") == .orderedSame || seriesName != nil
    }

    enum CodingKeys: String, CodingKey {
        case id, title, type, seriesName, seriesId, seasonId, seasonNumber, episodeNumber, overview
        case localVideoFilename, localImageFilename, localSeriesImageFilename
        case playbackPositionTicks, runtimeTicks, isPlayed, needsServerSync
        case sizeInBytes, downloadDate
    }

    init(
        id: String,
        title: String,
        type: String,
        seriesName: String? = nil,
        seriesId: String? = nil,
        seasonId: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        overview: String? = nil,
        localVideoFilename: String,
        localImageFilename: String? = nil,
        localSeriesImageFilename: String? = nil,
        playbackPositionTicks: Int64 = 0,
        runtimeTicks: Int64? = nil,
        isPlayed: Bool = false,
        needsServerSync: Bool = false,
        sizeInBytes: Int64,
        downloadDate: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.type = type
        self.seriesName = seriesName
        self.seriesId = seriesId
        self.seasonId = seasonId
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.overview = overview
        self.localVideoFilename = localVideoFilename
        self.localImageFilename = localImageFilename
        self.localSeriesImageFilename = localSeriesImageFilename
        self.playbackPositionTicks = playbackPositionTicks
        self.runtimeTicks = runtimeTicks
        self.isPlayed = isPlayed
        self.needsServerSync = needsServerSync
        self.sizeInBytes = sizeInBytes
        self.downloadDate = downloadDate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        type = try c.decode(String.self, forKey: .type)
        seriesName = try c.decodeIfPresent(String.self, forKey: .seriesName)
        seriesId = try c.decodeIfPresent(String.self, forKey: .seriesId)
        seasonId = try c.decodeIfPresent(String.self, forKey: .seasonId)
        seasonNumber = try c.decodeIfPresent(Int.self, forKey: .seasonNumber)
        episodeNumber = try c.decodeIfPresent(Int.self, forKey: .episodeNumber)
        overview = try c.decodeIfPresent(String.self, forKey: .overview)
        localVideoFilename = try c.decode(String.self, forKey: .localVideoFilename)
        localImageFilename = try c.decodeIfPresent(String.self, forKey: .localImageFilename)
        localSeriesImageFilename = try c.decodeIfPresent(String.self, forKey: .localSeriesImageFilename)
        playbackPositionTicks = (try c.decodeIfPresent(Int64.self, forKey: .playbackPositionTicks)) ?? 0
        runtimeTicks = try c.decodeIfPresent(Int64.self, forKey: .runtimeTicks)
        isPlayed = (try c.decodeIfPresent(Bool.self, forKey: .isPlayed)) ?? false
        needsServerSync = (try c.decodeIfPresent(Bool.self, forKey: .needsServerSync)) ?? false
        sizeInBytes = try c.decode(Int64.self, forKey: .sizeInBytes)
        downloadDate = try c.decode(Date.self, forKey: .downloadDate)
    }

    func toJFItemDto() -> JFItemDto {
        JFItemDto(
            Id: id,
            Name: title,
            Type: type,
            Overview: overview,
            ImageTags: nil,
            BackdropImageTags: nil,
            RunTimeTicks: runtimeTicks,
            Genres: nil,
            IndexNumber: episodeNumber,
            ParentIndexNumber: seasonNumber,
            UserData: JFUserData(PlaybackPositionTicks: playbackPositionTicks, Played: isPlayed),
            ProductionYear: nil,
            OfficialRating: nil,
            SeasonId: seasonId,
            SeriesName: seriesName,
            SeriesId: seriesId,
            SeriesPrimaryImageTag: nil,
            ParentBackdropItemId: nil,
            ParentBackdropImageTags: nil
        )
    }
}

struct DownloadedSeriesGroup: Identifiable {
    var id: String { seriesId ?? seriesName }
    let seriesName: String
    let seriesId: String?
    let seriesThumbImageFilename: String?
    var episodes: [DownloadedItem]

    var totalSizeInBytes: Int64 {
        episodes.reduce(0) { $0 + $1.sizeInBytes }
    }
}

@MainActor
class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()
    
    @Published var downloadedItems: [DownloadedItem] = []
    @Published var activeDownloads: [String: Double] = [:] // itemId: progress (0.0 to 1.0)
    
    // Storage info
    @Published var totalSpace: Int64 = 0
    @Published var freeSpace: Int64 = 0
    @Published var liveFinUsage: Int64 = 0
    
    // Settings
    @AppStorage("downloadQuality") var downloadQuality: String = "1080p" // Original, 1080p, 720p, 480p
    
    private let downloadsMetadataURL: URL
    
    override init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.downloadsMetadataURL = docs.appendingPathComponent("downloads_metadata.json")
        super.init()
        
        loadMetadata()
        calculateStorage()
    }

    var seriesGroups: [DownloadedSeriesGroup] {
        let episodeItems = downloadedItems.filter { $0.isEpisode }
        let grouped = Dictionary(grouping: episodeItems) { item -> String in
            item.seriesId ?? item.seriesName ?? item.title
        }

        return grouped.compactMap { key, items in
            guard let first = items.first,
                  let sName = first.seriesName ?? (first.type.caseInsensitiveCompare("Episode") == .orderedSame ? first.title : nil) else {
                return nil
            }
            let thumb = items.compactMap { $0.localSeriesImageFilename }.first
                ?? items.compactMap { $0.localImageFilename }.first
            let sortedEpisodes = items.sorted {
                if let s1 = $0.seasonNumber, let s2 = $1.seasonNumber, s1 != s2 {
                    return s1 < s2
                }
                if let e1 = $0.episodeNumber, let e2 = $1.episodeNumber {
                    return e1 < e2
                }
                return $0.title < $1.title
            }
            return DownloadedSeriesGroup(
                seriesName: sName,
                seriesId: first.seriesId,
                seriesThumbImageFilename: thumb,
                episodes: sortedEpisodes
            )
        }.sorted { $0.seriesName.localizedCaseInsensitiveCompare($1.seriesName) == .orderedAscending }
    }

    var standaloneMovies: [DownloadedItem] {
        downloadedItems.filter { !$0.isEpisode }
    }
    
    func calculateStorage() {
        let fileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        do {
            let values = try fileURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
            self.freeSpace = values.volumeAvailableCapacityForImportantUsage ?? 0
            self.totalSpace = Int64(values.volumeTotalCapacity ?? 0)
            
            var usage: Int64 = 0
            if let enumerator = FileManager.default.enumerator(at: fileURL, includingPropertiesForKeys: [.fileSizeKey]) {
                for case let url as URL in enumerator {
                    let res = try url.resourceValues(forKeys: [.fileSizeKey])
                    usage += Int64(res.fileSize ?? 0)
                }
            }
            self.liveFinUsage = usage
        } catch {
            print("Storage calculation error: \(error)")
        }
    }
    
    // MARK: - Download Operations
    
    func download(item: JFItemDto, appState: AppState) {
        guard activeDownloads[item.Id] == nil else { return } // Already downloading
        if downloadedItems.contains(where: { $0.id == item.Id }) { return } // Already downloaded
        
        self.activeDownloads[item.Id] = 0.0
        
        Task {
            guard let url = getDownloadURL(for: item, appState: appState) else {
                await MainActor.run { self.activeDownloads[item.Id] = nil }
                return
            }
            
            let (cachedImageFilename, cachedSeriesThumbFilename) = await cacheImages(for: item, appState: appState)
            
            var request = URLRequest(url: url)
            request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
            
            do {
                let (tempLocalUrl, response) = try await URLSession.shared.download(for: request, delegate: DownloadProgressDelegate(itemId: item.Id, manager: self))
                
                guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                    print("Download failed with status: \((response as? HTTPURLResponse)?.statusCode ?? -1)")
                    await MainActor.run { self.activeDownloads[item.Id] = nil }
                    return
                }
                
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let destinationFilename = "\(item.Id).mp4"
                let destinationURL = docs.appendingPathComponent(destinationFilename)
                
                try? FileManager.default.removeItem(at: destinationURL)
                try FileManager.default.moveItem(at: tempLocalUrl, to: destinationURL)
                
                let attr = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
                let size = attr?[.size] as? Int64 ?? 0
                
                let finalItem = DownloadedItem(
                    id: item.Id,
                    title: item.Name,
                    type: item.Type,
                    seriesName: item.SeriesName,
                    seriesId: item.SeriesId,
                    seasonId: item.SeasonId,
                    seasonNumber: item.ParentIndexNumber,
                    episodeNumber: item.IndexNumber,
                    overview: item.Overview,
                    localVideoFilename: destinationFilename,
                    localImageFilename: cachedImageFilename,
                    localSeriesImageFilename: cachedSeriesThumbFilename,
                    playbackPositionTicks: item.UserData?.PlaybackPositionTicks ?? 0,
                    runtimeTicks: item.RunTimeTicks,
                    isPlayed: item.UserData?.Played ?? false,
                    needsServerSync: false,
                    sizeInBytes: size,
                    downloadDate: Date()
                )
                
                await MainActor.run {
                    self.downloadedItems.append(finalItem)
                    self.saveMetadata()
                    self.activeDownloads[item.Id] = nil
                    self.calculateStorage()
                }
            } catch {
                print("Download failed: \(error)")
                await MainActor.run { self.activeDownloads[item.Id] = nil }
            }
        }
    }
    
    func downloadSeason(episodes: [JFItemDto], appState: AppState) {
        for episode in episodes {
            download(item: episode, appState: appState)
        }
    }
    
    func deleteDownload(itemId: String) {
        if let index = downloadedItems.firstIndex(where: { $0.id == itemId }) {
            let item = downloadedItems[index]
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let videoURL = docs.appendingPathComponent(item.localVideoFilename)
            
            try? FileManager.default.removeItem(at: videoURL)
            if let img = item.localImageFilename {
                try? FileManager.default.removeItem(at: docs.appendingPathComponent(img))
            }
            
            downloadedItems.remove(at: index)
            
            // Clean up series thumb if no other episode uses it
            if let sThumb = item.localSeriesImageFilename,
               !downloadedItems.contains(where: { $0.localSeriesImageFilename == sThumb }) {
                try? FileManager.default.removeItem(at: docs.appendingPathComponent(sThumb))
            }
            
            saveMetadata()
            calculateStorage()
        }
    }

    func deleteSeries(seriesKey: String) {
        let episodesToDelete = downloadedItems.filter { ($0.seriesId ?? $0.seriesName) == seriesKey }
        for ep in episodesToDelete {
            deleteDownload(itemId: ep.id)
        }
    }

    func updatePlaybackProgress(itemId: String, positionTicks: Int64, durationTicks: Int64, isPlayed: Bool) {
        guard let index = downloadedItems.firstIndex(where: { $0.id == itemId }) else { return }
        downloadedItems[index].playbackPositionTicks = positionTicks
        if durationTicks > 0 {
            downloadedItems[index].runtimeTicks = durationTicks
        }
        downloadedItems[index].isPlayed = isPlayed
        downloadedItems[index].needsServerSync = true
        saveMetadata()
    }

    func syncPendingPlaystates(appState: AppState) {
        guard !appState.accessToken.isEmpty, !appState.serverURL.isEmpty else { return }
        let pending = downloadedItems.filter { $0.needsServerSync }
        guard !pending.isEmpty else { return }

        Task {
            for item in pending {
                let positionTicks = item.isPlayed ? (item.runtimeTicks ?? item.playbackPositionTicks) : item.playbackPositionTicks
                appState.reportPlaybackStopped(itemId: item.id, positionTicks: positionTicks)
                if item.isPlayed {
                    appState.markItemPlayed(itemId: item.id)
                }
                await MainActor.run {
                    if let idx = self.downloadedItems.firstIndex(where: { $0.id == item.id }) {
                        self.downloadedItems[idx].needsServerSync = false
                        self.saveMetadata()
                    }
                }
            }
        }
    }
    
    // MARK: - Helpers
    
    private func getDownloadURL(for item: JFItemDto, appState: AppState) -> URL? {
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        
        if downloadQuality == "Original" {
            return URL(string: "\(base)/Items/\(item.Id)/Download?api_key=\(appState.accessToken)")
        } else {
            let bitrate: Int
            switch downloadQuality {
            case "1080p": bitrate = 8_000_000
            case "720p": bitrate = 4_000_000
            case "480p": bitrate = 1_500_000
            default: bitrate = 8_000_000
            }
            let urlStr = "\(base)/Videos/\(item.Id)/stream.mp4?Static=true&VideoCodec=h264&AudioCodec=aac&MaxVideoBitrate=\(bitrate)&api_key=\(appState.accessToken)"
            return URL(string: urlStr)
        }
    }
    
    private func cacheImages(for item: JFItemDto, appState: AppState) async -> (itemImage: String?, seriesThumb: String?) {
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        let isEpisode = item.Type.caseInsensitiveCompare("Episode") == .orderedSame || item.SeriesName != nil
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

        if isEpisode {
            // 1. Cache Episode image
            var episodeFilename: String? = nil
            let epFile = "\(item.Id)_episode.jpg"
            let epURL = docs.appendingPathComponent(epFile)
            if FileManager.default.fileExists(atPath: epURL.path) {
                episodeFilename = epFile
            } else {
                let tag = item.ImageTags?["Primary"] ?? item.primaryImageTag
                let urlStr = (tag != nil) ? "\(base)/Items/\(item.Id)/Images/Primary?tag=\(tag!)&maxWidth=500" : "\(base)/Items/\(item.Id)/Images/Primary?maxWidth=500"
                if let url = URL(string: urlStr) {
                    var req = URLRequest(url: url)
                    req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
                    if let (data, resp) = try? await URLSession.shared.data(for: req),
                       let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                        try? data.write(to: epURL)
                        episodeFilename = epFile
                    }
                }
            }

            // 2. Cache Show Thumb image
            var seriesThumbFilename: String? = nil
            let sId = item.SeriesId ?? item.effectiveImageItemId
            let sThumbFile = "series_\(sId)_thumb.jpg"
            let sThumbURL = docs.appendingPathComponent(sThumbFile)
            if FileManager.default.fileExists(atPath: sThumbURL.path) {
                seriesThumbFilename = sThumbFile
            } else {
                var fetchedData: Data? = nil
                if let thumbUrl = URL(string: "\(base)/Items/\(sId)/Images/Thumb?maxWidth=600") {
                    var req = URLRequest(url: thumbUrl)
                    req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
                    if let (data, resp) = try? await URLSession.shared.data(for: req),
                       let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                        fetchedData = data
                    }
                }

                if fetchedData == nil, let primaryUrl = URL(string: "\(base)/Items/\(sId)/Images/Primary?maxWidth=600") {
                    var req = URLRequest(url: primaryUrl)
                    req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
                    if let (data, resp) = try? await URLSession.shared.data(for: req),
                       let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                        fetchedData = data
                    }
                }

                if let data = fetchedData {
                    try? data.write(to: sThumbURL)
                    seriesThumbFilename = sThumbFile
                }
            }

            return (episodeFilename, seriesThumbFilename)
        } else {
            // Standalone Movie / Content image
            let movieFile = "\(item.Id)_thumb.jpg"
            let movieURL = docs.appendingPathComponent(movieFile)
            if FileManager.default.fileExists(atPath: movieURL.path) {
                return (movieFile, nil)
            }

            var fetchedData: Data? = nil
            if let thumbTag = item.ImageTags?["Thumb"],
               let url = URL(string: "\(base)/Items/\(item.Id)/Images/Thumb?tag=\(thumbTag)&maxWidth=500") {
                var req = URLRequest(url: url)
                req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                    fetchedData = data
                }
            }

            if fetchedData == nil {
                let tag = item.ImageTags?["Primary"] ?? item.primaryImageTag
                let urlStr = (tag != nil) ? "\(base)/Items/\(item.Id)/Images/Primary?tag=\(tag!)&maxWidth=500" : "\(base)/Items/\(item.Id)/Images/Primary?maxWidth=500"
                if let url = URL(string: urlStr) {
                    var req = URLRequest(url: url)
                    req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
                    if let (data, resp) = try? await URLSession.shared.data(for: req),
                       let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                        fetchedData = data
                    }
                }
            }

            if let data = fetchedData {
                try? data.write(to: movieURL)
                return (movieFile, nil)
            }
            return (nil, nil)
        }
    }
    
    // MARK: - Persistence
    
    private func saveMetadata() {
        if let data = try? JSONEncoder().encode(downloadedItems) {
            try? data.write(to: downloadsMetadataURL)
        }
    }
    
    private func loadMetadata() {
        if let data = try? Data(contentsOf: downloadsMetadataURL),
           let items = try? JSONDecoder().decode([DownloadedItem].self, from: data) {
            self.downloadedItems = items
        }
    }
}

// Helper delegate to track progress during the async download
class DownloadProgressDelegate: NSObject, URLSessionTaskDelegate {
    let itemId: String
    weak var manager: DownloadManager?
    
    init(itemId: String, manager: DownloadManager) {
        self.itemId = itemId
        self.manager = manager
    }
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            self.manager?.activeDownloads[self.itemId] = progress
        }
    }
}

// MARK: - Downloads UI

struct DownloadsView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var manager = DownloadManager.shared
    
    @State private var itemToPlay: DownloadedItem? = nil
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                storageSection
                    .padding(.horizontal)
                    .padding(.top, 16)
                
                settingsSection
                    .padding(.horizontal)
                
                if manager.downloadedItems.isEmpty && manager.activeDownloads.isEmpty {
                    emptyState
                } else {
                    downloadsList
                        .padding(.horizontal)
                }
            }
        }
        .navigationTitle("Downloads")
        .onAppear {
            manager.calculateStorage()
            manager.syncPendingPlaystates(appState: appState)
        }
        .fullScreenCover(item: $itemToPlay) { item in
            OfflinePlayerWrapper(item: item)
                .environmentObject(appState)
        }
    }
    
    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Storage")
                .font(.headline)
            
            GeometryReader { geo in
                let total = Double(max(manager.totalSpace, 1))
                let appUsageRatio = min(Double(manager.liveFinUsage) / total, 1.0)
                let otherUsageRatio = min(Double(manager.totalSpace - manager.freeSpace - manager.liveFinUsage) / total, 1.0)
                
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.blue)
                        .frame(width: geo.size.width * CGFloat(appUsageRatio))
                    Rectangle()
                        .fill(Color.gray.opacity(0.5))
                        .frame(width: geo.size.width * CGFloat(max(0, otherUsageRatio)))
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                }
                .cornerRadius(6)
            }
            .frame(height: 12)
            
            HStack {
                Circle().fill(Color.blue).frame(width: 8, height: 8)
                Text("LiveFin: \(formatBytes(manager.liveFinUsage))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Circle().fill(Color.gray.opacity(0.2)).frame(width: 8, height: 8)
                Text("Free: \(formatBytes(manager.freeSpace))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
    }
    
    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settings")
                .font(.headline)
            
            HStack {
                Text("Download Quality")
                Spacer()
                Picker("Quality", selection: $manager.downloadQuality) {
                    Text("Original").tag("Original")
                    Text("1080p (Fast)").tag("1080p")
                    Text("720p").tag("720p")
                    Text("480p").tag("480p")
                }
                .pickerStyle(.menu)
            }
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
    }
    
    private var downloadsList: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Downloaded Content")
                .font(.title2.bold())
            
            // Active Downloads
            ForEach(manager.activeDownloads.keys.sorted(), id: \.self) { itemId in
                if let progress = manager.activeDownloads[itemId] {
                    HStack {
                        ProgressView(value: progress)
                            .progressViewStyle(LinearProgressViewStyle())
                        Text("\(Int(progress * 100))%")
                            .font(.caption.bold())
                            .foregroundColor(.blue)
                    }
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                }
            }
            
            // Series Folders
            let seriesGroups = manager.seriesGroups
            if !seriesGroups.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Series")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    
                    ForEach(seriesGroups) { series in
                        NavigationLink {
                            DownloadedSeriesFolderView(series: series, onPlayEpisode: { ep in
                                self.itemToPlay = ep
                            })
                            .environmentObject(appState)
                        } label: {
                            DownloadedSeriesFolderRow(series: series)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                manager.deleteSeries(seriesKey: series.id)
                            } label: {
                                Label("Delete Series", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            
            // Standalone Movies / Content
            let movies = manager.standaloneMovies
            if !movies.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    if !seriesGroups.isEmpty {
                        Text("Movies & Other")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                    
                    ForEach(movies) { item in
                        Button {
                            self.itemToPlay = item
                        } label: {
                            DownloadedItemRow(item: item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                manager.deleteDownload(itemId: item.id)
                            } label: {
                                Label("Delete Download", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }
    
    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 48))
                .foregroundColor(.gray)
            Text("No Downloads")
                .font(.title2.bold())
            Text("Movies and episodes you download will appear here for offline viewing.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .padding(.top, 60)
    }
    
    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

// MARK: - Series Folder Row (Shows the Show's Thumb Image)

struct DownloadedSeriesFolderRow: View {
    let series: DownloadedSeriesGroup
    
    var body: some View {
        HStack(spacing: 16) {
            // Show's thumb image
            ZStack(alignment: .bottomTrailing) {
                if let imgName = series.seriesThumbImageFilename,
                   let uiImage = UIImage(contentsOfFile: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(imgName).path) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 110, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 110, height: 62)
                }
                
            }
            .frame(width: 110, height: 62)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(series.seriesName)
                    .font(.headline)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                
                Text("\(series.episodes.count) Episode\(series.episodes.count == 1 ? "" : "s") • \(ByteCountFormatter().string(fromByteCount: series.totalSizeInBytes))")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Image(systemName: "chevron.right")
                .font(.subheadline.bold())
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
    }
}

// MARK: - Series Folder Detail View (Shows Individual Episodes with Episode Images)

struct DownloadedSeriesFolderView: View {
    let series: DownloadedSeriesGroup
    var onPlayEpisode: (DownloadedItem) -> Void
    @EnvironmentObject var appState: AppState
    @ObservedObject private var manager = DownloadManager.shared
    @State private var playingEpisode: DownloadedItem? = nil

    var currentEpisodes: [DownloadedItem] {
        manager.seriesGroups.first(where: { $0.id == series.id })?.episodes ?? series.episodes
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header with Show Thumb
                if let thumbName = series.seriesThumbImageFilename,
                   let uiImage = UIImage(contentsOfFile: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(thumbName).path) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal)
                        .padding(.top, 8)
                }

                HStack {
                    Text("\(currentEpisodes.count) Episode\(currentEpisodes.count == 1 ? "" : "s")")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(ByteCountFormatter().string(fromByteCount: series.totalSizeInBytes))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal)

                // List of Individual Episodes
                VStack(spacing: 12) {
                    ForEach(currentEpisodes) { episode in
                        Button {
                            self.playingEpisode = episode
                        } label: {
                            DownloadedEpisodeRow(item: episode)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                manager.deleteDownload(itemId: episode.id)
                            } label: {
                                Label("Delete Episode", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
        .navigationTitle(series.seriesName)
        .fullScreenCover(item: $playingEpisode) { ep in
            OfflinePlayerWrapper(item: ep, playlist: currentEpisodes)
                .environmentObject(appState)
        }
    }
}

// MARK: - Individual Episode Row (Shows Episode's Own Image)

struct DownloadedEpisodeRow: View {
    let item: DownloadedItem

    var body: some View {
        HStack(spacing: 14) {
            // Episode's own image
            ZStack(alignment: .bottomLeading) {
                if let imgName = item.localImageFilename,
                   let uiImage = UIImage(contentsOfFile: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(imgName).path) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 110, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 110, height: 62)
                        .overlay(Image(systemName: "tv").foregroundColor(.white))
                }

                // Watched checkmark
                if item.isPlayed {
                    ZStack {
                        Circle().fill(Color.black.opacity(0.6)).frame(width: 20, height: 20)
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.green)
                    }
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }

                // Progress bar
                if let total = item.runtimeTicks, total > 0, item.playbackPositionTicks > 0, !item.isPlayed {
                    let progress = min(CGFloat(item.playbackPositionTicks) / CGFloat(total), 1.0)
                    Rectangle()
                        .fill(Color.blue)
                        .frame(width: 110 * progress, height: 3)
                        .clipShape(RoundedRectangle(cornerRadius: 1))
                }
            }
            .frame(width: 110, height: 62)

            VStack(alignment: .leading, spacing: 4) {
                // Sxx • Exx badge
                let s = item.seasonNumber.map { "S\($0)" }
                let e = item.episodeNumber.map { "E\($0)" }
                let se = [s, e].compactMap { $0 }.joined(separator: " • ")
                if !se.isEmpty {
                    Text(se)
                        .font(.caption.bold())
                        .foregroundColor(.blue)
                }

                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if let ticks = item.runtimeTicks, ticks > 0 {
                        let minutes = Int(ticks / 10_000_000 / 60)
                        Text("\(minutes)m")
                    }
                    Text(ByteCountFormatter().string(fromByteCount: item.sizeInBytes))
                }
                .font(.caption2)
                .foregroundColor(.secondary)
            }

            Spacer()

            Image(systemName: "play.circle.fill")
                .font(.title2)
                .foregroundColor(.blue)
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
    }
}

// MARK: - Standalone Item Row (Movies)

struct DownloadedItemRow: View {
    let item: DownloadedItem
    
    var body: some View {
        HStack(spacing: 16) {
            ZStack(alignment: .bottomLeading) {
                if let imgName = item.localImageFilename,
                   let uiImage = UIImage(contentsOfFile: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(imgName).path) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 100, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 100, height: 60)
                        .overlay(Image(systemName: "film").foregroundColor(.white))
                }

                if item.isPlayed {
                    ZStack {
                        Circle().fill(Color.black.opacity(0.6)).frame(width: 20, height: 20)
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.green)
                    }
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }

                if let total = item.runtimeTicks, total > 0, item.playbackPositionTicks > 0, !item.isPlayed {
                    let progress = min(CGFloat(item.playbackPositionTicks) / CGFloat(total), 1.0)
                    Rectangle()
                        .fill(Color.blue)
                        .frame(width: 100 * progress, height: 3)
                        .clipShape(RoundedRectangle(cornerRadius: 1))
                }
            }
            .frame(width: 100, height: 60)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
                if let series = item.seriesName {
                    Text(series)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                
                HStack(spacing: 8) {
                    if let ticks = item.runtimeTicks, ticks > 0 {
                        let minutes = Int(ticks / 10_000_000 / 60)
                        Text("\(minutes)m")
                    }
                    Text(ByteCountFormatter().string(fromByteCount: item.sizeInBytes))
                }
                .font(.caption2)
                .foregroundColor(.secondary)
            }
            Spacer()
            
            Image(systemName: "play.circle.fill")
                .font(.title)
                .foregroundColor(.blue)
        }
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(12)
    }
}

// Wrapper to launch the native PlanktonPlayer with local file URL
struct OfflinePlayerWrapper: View {
    let item: DownloadedItem
    var playlist: [DownloadedItem] = []
    @EnvironmentObject var appState: AppState
    
    var body: some View {
        let activePlaylist = playlist.isEmpty ? [item] : playlist
        let startIndex = activePlaylist.firstIndex(where: { $0.id == item.id }) ?? 0
        let dtos = activePlaylist.map { $0.toJFItemDto() }
        
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let fileURL = docs.appendingPathComponent(item.localVideoFilename)
        
        return PlanktonPlayerView(
            playlist: dtos,
            startIndex: startIndex,
            seriesName: item.seriesName,
            appState: appState,
            localFileURL: fileURL
        )
    }
}
#endif
