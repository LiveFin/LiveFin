//
//  RecordingsView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/6/26.
//

import SwiftUI

enum ActiveEditTimer: Identifiable {
    case single(String)
    case series(String)
    var id: String {
        switch self {
        case .single(let id): return "single_\(id)"
        case .series(let id): return "series_\(id)"
        }
    }
}

struct RecordingsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel: RecordingsViewModel
    @State private var selectedTab = 0
    
    @State private var activeEditTimer: ActiveEditTimer?
    
    // Stream Resolving States
    @State private var activeStreamURLItem: StreamURLItem?
    @State private var activeStreamChannel: LiveTvChannelDto?
    @State private var activeStreamProgram: JFProgram?
    @State private var isResolvingStreamId: String? = nil
    
    let embeddedInNavigation: Bool
    
    init(appState: AppState, embeddedInNavigation: Bool = true) {
        self.embeddedInNavigation = embeddedInNavigation
        _viewModel = StateObject(wrappedValue: RecordingsViewModel(appState: appState))
    }
    
    var body: some View {
        if embeddedInNavigation {
            NavigationStack {
                mainContent
                    .navigationTitle("DVR")
                    .toolbarTitleDisplayMode(.large)
            }
        } else {
            mainContent
        }
    }
    
    private var mainContent: some View {
        VStack(spacing: 0) {
            Picker("Recordings", selection: $selectedTab) {
                Text("Scheduled").tag(0)
                Text("Recorded").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            
            if selectedTab == 0 {
                if viewModel.isScheduledLoading && viewModel.scheduledTimers.isEmpty && viewModel.scheduledSeriesTimers.isEmpty {
                    Spacer()
                    ProgressView("Loading Scheduled Recordings...")
                    Spacer()
                } else if viewModel.scheduledTimers.isEmpty && viewModel.scheduledSeriesTimers.isEmpty {
                    emptyScheduledState
                } else {
                    scheduledList
                }
            } else {
                if viewModel.isRecordedLoading && viewModel.pastRecordings.isEmpty {
                    Spacer()
                    ProgressView("Loading Recordings...")
                    Spacer()
                } else if viewModel.pastRecordings.isEmpty {
                    emptyRecordedState
                } else {
                    recordedList
                }
            }
        }
        .task {
            await viewModel.fetchAll()
        }
        .refreshable {
            await viewModel.fetchAll()
        }
        .sheet(item: $activeEditTimer) { editType in
            switch editType {
            case .single(let id):
                TimerEditView(timerId: id, isSeries: false) {
                    Task { await viewModel.fetchAll() }
                }
                .environmentObject(appState)
            case .series(let id):
                TimerEditView(timerId: id, isSeries: true) {
                    Task { await viewModel.fetchAll() }
                }
                .environmentObject(appState)
            }
        }
        .fullScreenCover(item: $activeStreamURLItem) { item in
            DragonetPlayerView(
                streamURL: item.url,
                channel: activeStreamChannel,
                program: activeStreamProgram,
                appState: appState,
                onPlaybackError: { _ in activeStreamURLItem = nil }
            )
            .environmentObject(appState)
        }
    }
    
    // MARK: - Empty States
    
    private var emptyScheduledState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "record.circle")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("No Scheduled Recordings")
                .font(.headline)
            Text("Record upcoming TV shows, movies, or series from the Guide or Live TV player.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var emptyRecordedState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "film.stack")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("No Past Recordings")
                .font(.headline)
            Text("Completed TV and movie recordings will appear here once finished.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    // MARK: - Scheduled List
    
    private var scheduledList: some View {
        List {
            // Horizontal Series Lineup
            if !viewModel.scheduledSeriesTimers.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(viewModel.scheduledSeriesTimers) { timer in
                                SeriesCard(
                                    timer: timer,
                                    baseServerURL: appState.serverURL,
                                    canManage: appState.canManageRecordings,
                                    onEdit: {
                                        if appState.canManageRecordings {
                                            activeEditTimer = .series(timer.Id)
                                        }
                                    },
                                    onCancel: {
                                        if appState.canManageRecordings {
                                            Task { await viewModel.cancelSeriesTimer(id: timer.Id) }
                                        }
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    HStack {
                        Text("Series")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Spacer()
                        Text("\(viewModel.scheduledSeriesTimers.count)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .textCase(nil)
                }
            }
            
            // In Progress Section
            if !viewModel.inProgressTimers.isEmpty {
                Section {
                    ForEach(viewModel.inProgressTimers) { timer in
                        timerRow(for: timer, isInProgress: true)
                    }
                } header: {
                    HStack(spacing: 6) {
                        Circle().fill(Color.red).frame(width: 8, height: 8)
                        Text("Recording Now")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Spacer()
                        Text("\(viewModel.inProgressTimers.count)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .textCase(nil)
                }
            }
            
            // Upcoming Episodes & Movies Section
            if !viewModel.upcomingTimers.isEmpty {
                Section {
                    ForEach(viewModel.upcomingTimers) { timer in
                        timerRow(for: timer, isInProgress: false)
                    }
                } header: {
                    HStack {
                        Text("Upcoming Episodes & Movies")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Spacer()
                        Text("\(viewModel.upcomingTimers.count)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .textCase(nil)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
    
    // MARK: - Timer Row
    
    @ViewBuilder
    private func timerRow(for timer: JFTimer, isInProgress: Bool) -> some View {
        Button {
            if isInProgress {
                startChannelPlayback(for: timer)
            } else if appState.canManageRecordings {
                activeEditTimer = .single(timer.Id)
            }
        } label: {
            HStack(alignment: .center, spacing: 14) {
                // Channel / Program artwork
                if let cid = timer.ChannelId {
                    ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(.secondarySystemBackground))
                        .frame(width: 48, height: 48)
                        .overlay(Image(systemName: "tv").foregroundColor(.secondary))
                }
                
                // Metadata
                VStack(alignment: .leading, spacing: 4) {
                    Text(timer.Name ?? "Unknown Program")
                        .font(.body)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    
                    if let channel = timer.ChannelName, !channel.isEmpty {
                        Text(channel)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    
                    if let formattedTime = formattedSchedule(start: timer.parsedStartDate, end: timer.parsedEndDate) {
                        Text(formattedTime)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    if let overview = timer.Overview, !overview.isEmpty {
                        Text(overview)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                            .padding(.top, 1)
                    }
                }
                
                Spacer()
                
                // Status / Action
                if isInProgress {
                    if isResolvingStreamId == timer.Id {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        HStack(spacing: 5) {
                            Circle().fill(Color.red).frame(width: 7, height: 7)
                            Text("REC")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.red)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.12))
                        .clipShape(Capsule())
                    }
                } else if timer.SeriesTimerId != nil && !(timer.SeriesTimerId!.isEmpty) {
                    Text("Series")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Capsule())
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isResolvingStreamId != nil)
        .padding(.vertical, 4)
        .contextMenu {
            if isInProgress {
                Button {
                    startChannelPlayback(for: timer)
                } label: {
                    Label("Watch Live", systemImage: "play.circle")
                }
            }
            if appState.canManageRecordings {
                Button {
                    activeEditTimer = .single(timer.Id)
                } label: {
                    Label("Edit Recording", systemImage: "slider.horizontal.3")
                }
                Button(role: .destructive) {
                    Task { await viewModel.cancelTimer(id: timer.Id) }
                } label: {
                    Label("Cancel Recording", systemImage: "trash")
                }
            }
        }
        .swipeActions(edge: .trailing) {
            if appState.canManageRecordings {
                Button(role: .destructive) {
                    Task { await viewModel.cancelTimer(id: timer.Id) }
                } label: {
                    Label("Cancel", systemImage: "trash")
                }
            }
        }
    }
    
    private func startChannelPlayback(for timer: JFTimer) {
        Task {
            isResolvingStreamId = timer.Id
            defer { isResolvingStreamId = nil }
            
            if let cid = timer.ChannelId,
               let urlStr = await JFOpenLiveStreamService.resolveStreamURL(appState: appState, channelId: cid),
               let url = URL(string: urlStr) {
                activeStreamChannel = getChannelDto(for: timer)
                activeStreamProgram = getProgramDto(for: timer)
                activeStreamURLItem = StreamURLItem(url)
            }
        }
    }
    
    private func formattedSchedule(start: Date?, end: Date?) -> String? {
        guard let start else { return nil }
        let calendar = Calendar.current
        let timeFormatter = DateFormatter()
        timeFormatter.timeStyle = .short
        
        let startStr = timeFormatter.string(from: start)
        let timeRange: String
        if let end {
            timeRange = "\(startStr) – \(timeFormatter.string(from: end))"
        } else {
            timeRange = startStr
        }
        
        if calendar.isDateInToday(start) {
            return "Today, \(timeRange)"
        } else if calendar.isDateInTomorrow(start) {
            return "Tomorrow, \(timeRange)"
        } else {
            let df = DateFormatter()
            df.dateFormat = "EEE, MMM d"
            return "\(df.string(from: start)), \(timeRange)"
        }
    }
    
    // MARK: - Recorded List
    
    private var recordedList: some View {
        List {
            ForEach(viewModel.pastRecordings) { item in
                NavigationLink(destination: RecordingDestinationWrapper(item: item).environmentObject(appState)) {
                    HStack(alignment: .top, spacing: 14) {
                        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
                        
                        let isLandscape = item.Type.lowercased() == "episode" || item.Type.lowercased() == "program"
                        let imgWidth: CGFloat = isLandscape ? 130 : 80
                        let imgHeight: CGFloat = isLandscape ? 74 : 115
                        
                        if let tag = item.primaryImageTag {
                            CachedAsyncImage(url: URL(string: "\(base)/Items/\(item.Id)/Images/Primary?tag=\(tag)&maxWidth=400")) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFill()
                                case .failure, .empty:
                                    Color(.secondarySystemBackground)
                                        .overlay(Image(systemName: "film").foregroundColor(.secondary))
                                @unknown default:
                                    Color(.secondarySystemBackground)
                                }
                            }
                            .frame(width: imgWidth, height: imgHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(.secondarySystemBackground))
                                .frame(width: imgWidth, height: imgHeight)
                                .overlay(Image(systemName: "film").font(.title2).foregroundColor(.secondary))
                        }
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.Name)
                                .font(.body)
                                .fontWeight(.semibold)
                                .lineLimit(2)
                            
                            if let series = item.SeriesName, !series.isEmpty, series != item.Name {
                                Text(series)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            
                            HStack(spacing: 8) {
                                if let year = item.ProductionYear {
                                    Text(String(year))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                if let ticks = item.RunTimeTicks, ticks > 0 {
                                    let minutes = Int(ticks / 10_000_000 / 60)
                                    Text("\(minutes)m")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            
                            if let overview = item.Overview, !overview.isEmpty {
                                Text(overview)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                                    .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .contextMenu {
                    if appState.canManageRecordings {
                        Button(role: .destructive) {
                            Task { await viewModel.deleteRecording(id: item.Id) }
                        } label: {
                            Label("Delete Recording", systemImage: "trash")
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    if appState.canManageRecordings {
                        Button(role: .destructive) {
                            Task { await viewModel.deleteRecording(id: item.Id) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
    
    // MARK: - Helpers
    
    private func getChannelDto(for timer: JFTimer) -> LiveTvChannelDto? {
        guard let id = timer.ChannelId else { return nil }
        let name = timer.ChannelName ?? "Live TV"
        let jsonStr = """
        {"Id": "\(id)", "Name": "\(name)"}
        """
        guard let data = jsonStr.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(LiveTvChannelDto.self, from: data)
    }
    
    private func getProgramDto(for timer: JFTimer) -> JFProgram? {
        var dict: [String: Any] = [:]
        dict["Id"] = timer.ProgramId ?? UUID().uuidString
        dict["Name"] = timer.Name ?? "Unknown Program"
        if let overview = timer.Overview { dict["Overview"] = overview }
        if let start = timer.StartDate { dict["StartDate"] = start }
        if let end = timer.EndDate { dict["EndDate"] = end }
        dict["ChannelId"] = timer.ChannelId
        dict["ChannelName"] = timer.ChannelName
        return JFProgram(json: dict)
    }
}

// MARK: - Horizontal Series Card

struct SeriesCard: View {
    let timer: JFSeriesTimer
    let baseServerURL: String
    let canManage: Bool
    let onEdit: () -> Void
    let onCancel: () -> Void
    
    var body: some View {
        Button(action: onEdit) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    posterImage
                        .frame(width: 120, height: 175)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.2), radius: 4, x: 0, y: 2)
                    
                    if timer.RecordNewOnly == true {
                        Text("NEW")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .padding(6)
                    } else if timer.RecordAnyTime == true {
                        Text("ALL")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.green)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                            .padding(6)
                    }
                }
                
                Text(timer.Name ?? "Unknown Series")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(width: 120, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if canManage {
                Button {
                    onEdit()
                } label: {
                    Label("Edit Series Rule", systemImage: "slider.horizontal.3")
                }
                Button(role: .destructive) {
                    onCancel()
                } label: {
                    Label("Cancel Series Recording", systemImage: "trash")
                }
            }
        }
    }
    
    private var posterImage: some View {
        let base = baseServerURL.hasSuffix("/") ? String(baseServerURL.dropLast()) : baseServerURL
        let url = imageURL(for: timer, base: base)
        return CachedAsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .failure, .empty:
                ZStack {
                    Color(.secondarySystemBackground)
                    VStack(spacing: 6) {
                        Image(systemName: "tv")
                            .font(.system(size: 24))
                            .foregroundColor(.secondary)
                        Text(timer.Name ?? "")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .padding(.horizontal, 4)
                    }
                }
            @unknown default:
                Color(.secondarySystemBackground)
            }
        }
    }
    
    private func imageURL(for timer: JFSeriesTimer, base: String) -> URL? {
        if let itemId = timer.ParentPrimaryImageItemId, let tag = timer.ParentPrimaryImageTag {
            return URL(string: "\(base)/Items/\(itemId)/Images/Primary?maxWidth=400&tag=\(tag)")
        }
        if let itemId = timer.ParentThumbItemId, let tag = timer.ParentThumbImageTag {
            return URL(string: "\(base)/Items/\(itemId)/Images/Thumb?maxWidth=400&tag=\(tag)")
        }
        if let programId = timer.ProgramId, let tag = timer.ImageTags?["Primary"] {
            return URL(string: "\(base)/Items/\(programId)/Images/Primary?maxWidth=400&tag=\(tag)")
        }
        if let tag = timer.primaryImageTag {
            return URL(string: "\(base)/Items/\(timer.effectiveProgramId)/Images/Primary?maxWidth=400&tag=\(tag)")
        }
        return nil
    }
}

// MARK: - Dedicated Timer Editor

struct TimerEditView: View {
    let timerId: String
    let isSeries: Bool
    let onSave: () -> Void
    
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    
    @State private var timerName: String = ""
    @State private var prePaddingMinutes: Int = 0
    @State private var postPaddingMinutes: Int = 0
    @State private var recordNewOnly: Bool = false
    @State private var recordAnyTime: Bool = false
    @State private var recordAnyChannel: Bool = false
    @State private var isLoading = true
    @State private var isSaving = false
    
    // Internal backing properties to maintain server payload requirements
    @State private var channelId: String? = nil
    @State private var programId: String? = nil
    @State private var startDate: String? = nil
    @State private var endDate: String? = nil
    @State private var seriesTimerId: String? = nil
    
    var body: some View {
        NavigationStack {
            Form {
                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView("Loading Settings...")
                        Spacer()
                    }
                } else {
                    Section(header: Text("Recording Details")) {
                        Text(timerName.isEmpty ? "Timer Configuration" : timerName)
                            .font(.headline)
                    }
                    
                    Section(header: Text("Padding (Minutes)")) {
                        Stepper("Pre-Padding: \(prePaddingMinutes) min", value: $prePaddingMinutes, in: 0...60)
                        Stepper("Post-Padding: \(postPaddingMinutes) min", value: $postPaddingMinutes, in: 0...180)
                    }
                    
                    if isSeries {
                        Section(header: Text("Series Options")) {
                            Toggle("Record New Episodes Only", isOn: $recordNewOnly)
                            Toggle("Record Any Time", isOn: $recordAnyTime)
                            Toggle("Record on Any Channel", isOn: $recordAnyChannel)
                        }
                    }
                }
            }
            .navigationTitle(isSeries ? "Edit Series Rule" : "Edit Recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving..." : "Save") {
                        Task { await saveChanges() }
                    }
                    .disabled(isLoading || isSaving)
                }
            }
            .task {
                await loadTimerDetails()
            }
        }
    }
    
    private func loadTimerDetails() async {
        let endpoint = isSeries ? "LiveTv/SeriesTimers/\(timerId)" : "LiveTv/Timers/\(timerId)"
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent(endpoint) else {
            isLoading = false
            return
        }
        
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if !appState.accessToken.isEmpty {
            req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        }
        
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                isLoading = false
                return
            }
            
            if isSeries {
                let timer = try JSONDecoder().decode(JFSeriesTimer.self, from: data)
                timerName = timer.Name ?? "Series Rule"
                prePaddingMinutes = (timer.PrePaddingSeconds ?? 0) / 60
                postPaddingMinutes = (timer.PostPaddingSeconds ?? 0) / 60
                recordNewOnly = timer.RecordNewOnly ?? false
                recordAnyTime = timer.RecordAnyTime ?? false
                recordAnyChannel = timer.RecordAnyChannel ?? false
                channelId = timer.ChannelId
                programId = timer.ProgramId
            } else {
                let timer = try JSONDecoder().decode(JFTimer.self, from: data)
                timerName = timer.Name ?? "Scheduled Recording"
                prePaddingMinutes = (timer.PrePaddingSeconds ?? 0) / 60
                postPaddingMinutes = (timer.PostPaddingSeconds ?? 0) / 60
                channelId = timer.ChannelId
                programId = timer.ProgramId
                startDate = timer.StartDate
                endDate = timer.EndDate
                seriesTimerId = timer.SeriesTimerId
            }
        } catch {
            print("Failed to load timer details: \(error)")
        }
        
        isLoading = false
    }
    
    private func saveChanges() async {
        isSaving = true
        let endpoint = isSeries ? "LiveTv/SeriesTimers/\(timerId)" : "LiveTv/Timers/\(timerId)"
        let cleanBaseURL = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        guard let url = URL(string: cleanBaseURL)?.appendingPathComponent(endpoint) else {
            isSaving = false
            return
        }
        
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !appState.accessToken.isEmpty {
            req.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        }
        
        var payload: [String: Any] = [
            "Id": timerId,
            "PrePaddingSeconds": prePaddingMinutes * 60,
            "PostPaddingSeconds": postPaddingMinutes * 60
        ]
        
        if let channelId = channelId { payload["ChannelId"] = channelId }
        if let programId = programId { payload["ProgramId"] = programId }
        if let startDate = startDate { payload["StartDate"] = startDate }
        if let endDate = endDate { payload["EndDate"] = endDate }
        if let seriesTimerId = seriesTimerId { payload["SeriesTimerId"] = seriesTimerId }
        
        if isSeries {
            payload["RecordNewOnly"] = recordNewOnly
            payload["RecordAnyTime"] = recordAnyTime
            payload["RecordAnyChannel"] = recordAnyChannel
        }
        
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        
        _ = try? await URLSession.shared.data(for: req)
        
        isSaving = false
        onSave()
        dismiss()
    }
}

// MARK: - Existing Wrappers

struct RecordingDestinationWrapper: View {
    let item: JFItemDto
    @EnvironmentObject var appState: AppState
    @State private var targetItem: JFItemDto? = nil
    @State private var isLoading = true
    
    var body: some View {
        Group {
            if isLoading {
                VStack {
                    Spacer()
                    ProgressView("Resolving Media...")
                    Spacer()
                }
            } else {
                MediaItemDetailView(item: targetItem ?? item)
            }
        }
        .task {
            await resolveTarget()
        }
    }
    
    private func resolveTarget() async {
        guard let seriesId = item.SeriesId, !seriesId.isEmpty,
              let baseUrl = URL(string: appState.serverURL) else {
            isLoading = false
            return
        }
        
        let url = baseUrl.appendingPathComponent("Items/\(seriesId)")
        var request = URLRequest(url: url)
        if !appState.accessToken.isEmpty {
            request.setValue(appState.accessToken, forHTTPHeaderField: "X-Emby-Token")
        }
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                targetItem = try JSONDecoder().decode(JFItemDto.self, from: data)
            }
        } catch {
            print("Failed to resolve series item: \(error)")
        }
        isLoading = false
    }
}
