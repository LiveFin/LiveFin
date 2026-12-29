//
//  TVHomeView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/18/26.
//

import SwiftUI
import Combine

struct TVHomeView: View {
    @Binding var deepLinkedProgram: JFProgram?

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel
    @EnvironmentObject var coordinator: GlobalPlayerCoordinator

    let nowTimer = Timer.publish(every: 600, on: .main, in: .common).autoconnect()
    @State private var hasAppeared = false
    @State private var selectedCategory: HomeCategory = .all

    init(deepLinkedProgram: Binding<JFProgram?> = .constant(nil)) {
        _deepLinkedProgram = deepLinkedProgram
    }

    var body: some View {
        NavigationStack {
            ZStack {
                let hasChannels = !vm.channels.isEmpty
                let hasPrograms = !(vm.onNow.isEmpty && vm.shows.isEmpty && vm.movies.isEmpty && vm.news.isEmpty && vm.sports.isEmpty && vm.kids.isEmpty)
                let hasLibrary = !(vm.continueWatching.isEmpty && vm.upNext.isEmpty && vm.recentlyAdded.isEmpty)
                let isCompletelyEmpty = !hasChannels && !hasPrograms && !hasLibrary

                if vm.isLoading && isCompletelyEmpty {
                    ProgressView().scaleEffect(1.4)
                } else if vm.isOffline && isCompletelyEmpty {
                    emptyState(
                        systemImage: "network.slash",
                        title: "Cannot connect to your server",
                        subtitle: "Check that your Jellyfin server is reachable and try again."
                    )
                } else if !hasChannels && !hasLibrary {
                    emptyState(
                        systemImage: "pc",
                        title: "Jellyfin Not Configured",
                        subtitle: "Finish setting up your Jellyfin server with Live TV fully configured on the Admin Dashboard."
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 36) {
                            topBar

                            // Category Pills Bar
                            TVCategoryPillsBar(selectedCategory: $selectedCategory)

                            // Category Switcher Content
                            switch selectedCategory {
                            case .all:
                                allContentView(hasChannels: hasChannels, hasPrograms: hasPrograms)
                            case .recordings:
                                TVRecordingsCategoryView(appState: appState)
                                    .environmentObject(appState)
                                    .environmentObject(coordinator)
                            case .shows:
                                TVCategoryDetailContentView(
                                    category: .shows,
                                    programs: vm.shows,
                                    rowStyle: .landscape,
                                    emptyMessage: "No TV shows currently scheduled in your guide."
                                )
                                .environmentObject(appState)
                                .environmentObject(vm)
                                .environmentObject(coordinator)
                            case .movies:
                                TVCategoryDetailContentView(
                                    category: .movies,
                                    programs: vm.movies,
                                    rowStyle: .portrait,
                                    emptyMessage: "No movies currently scheduled in your guide."
                                )
                                .environmentObject(appState)
                                .environmentObject(vm)
                                .environmentObject(coordinator)
                            case .sports:
                                TVCategoryDetailContentView(
                                    category: .sports,
                                    programs: vm.sports,
                                    rowStyle: .landscape,
                                    emptyMessage: "No sporting events currently scheduled in your guide."
                                )
                                .environmentObject(appState)
                                .environmentObject(vm)
                                .environmentObject(coordinator)
                            case .kids:
                                TVCategoryDetailContentView(
                                    category: .kids,
                                    programs: vm.kids,
                                    rowStyle: .landscape,
                                    emptyMessage: "No kids programming currently scheduled in your guide."
                                )
                                .environmentObject(appState)
                                .environmentObject(vm)
                                .environmentObject(coordinator)
                            case .news:
                                TVCategoryDetailContentView(
                                    category: .news,
                                    programs: vm.news,
                                    rowStyle: .landscape,
                                    emptyMessage: "No news broadcasts currently scheduled in your guide."
                                )
                                .environmentObject(appState)
                                .environmentObject(vm)
                                .environmentObject(coordinator)
                            }
                        }
                        .padding(.bottom, 40)
                    }
                }
            }
            .task {
                guard !appState.serverURL.isEmpty else { return }
                if !hasAppeared {
                    hasAppeared = true
                    await performRefresh(force: true)
                }
            }
            .onChange(of: appState.serverURL) { old, new in
                if old != new { Task { await performRefresh(force: true) } }
            }
            .onChange(of: appState.isOnTheGoMode) { old, new in
                if old != new { Task { await performRefresh(force: true) } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .onTheGoModeActivated)) { _ in
                Task { await performRefresh(force: true) }
            }
            .onAppear {
                if (vm.isOffline || !hasAppeared) && !appState.serverURL.isEmpty {
                    hasAppeared = true
                    Task { await performRefresh(force: true) }
                }
            }
            .onChange(of: appState.isLoggedIn) { old, new in
                if new {
                    hasAppeared = false
                    Task { await performRefresh(force: true) }
                }
            }
            .onReceive(nowTimer) { _ in Task { await performRefresh(force: false) } }
            .navigationDestination(item: $deepLinkedProgram) { program in
                TVProgramView(program: program, appState: appState)
                    .environmentObject(appState)
                    .environmentObject(vm)
                    .environmentObject(coordinator)
            }
        }
    }

    // MARK: - All Content View (Home Dashboard)

    @ViewBuilder
    private func allContentView(hasChannels: Bool, hasPrograms: Bool) -> some View {
        VStack(alignment: .leading, spacing: 48) {
            if hasChannels && !hasPrograms {
                Text("For the best experience, add EPG data on your Admin Dashboard")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 60)
            }

            if !vm.onNow.isEmpty {
                SectionHeader("On Now")
                HorizontalProgramsRow(programs: vm.onNow, style: .landscapeLarge)
                    .environmentObject(vm)
                    .environmentObject(coordinator)
            }

            if !vm.channels.isEmpty {
                SectionHeader("Channels")
                HorizontalChannelsRow(channels: vm.channels)
                    .environmentObject(appState)
                    .environmentObject(coordinator)
            }

            if !vm.continueWatching.isEmpty {
                SectionHeader("Continue Watching")
                TVHorizontalItemsRow(items: vm.continueWatching, isLandscape: true, playDirectly: true)
                    .environmentObject(appState)
                    .environmentObject(coordinator)
            }

            if !vm.upNext.isEmpty {
                SectionHeader("Up Next")
                TVHorizontalItemsRow(items: vm.upNext, isLandscape: true, playDirectly: true)
                    .environmentObject(appState)
                    .environmentObject(coordinator)
            }

            if !vm.shows.isEmpty {
                SectionHeader("Shows")
                HorizontalProgramsRow(programs: vm.shows, style: .landscape)
                    .environmentObject(vm)
                    .environmentObject(coordinator)
            }

            if !vm.movies.isEmpty {
                SectionHeader("Movies")
                HorizontalProgramsRow(programs: vm.movies, style: .portrait)
                    .environmentObject(vm)
                    .environmentObject(coordinator)
            }

            if !vm.news.isEmpty {
                SectionHeader("News")
                HorizontalProgramsRow(programs: vm.news, style: .landscape)
                    .environmentObject(vm)
                    .environmentObject(coordinator)
            }

            if !vm.sports.isEmpty {
                SectionHeader("Sports")
                HorizontalProgramsRow(programs: vm.sports, style: .landscape)
                    .environmentObject(vm)
                    .environmentObject(coordinator)
            }

            if !vm.kids.isEmpty {
                SectionHeader("Kids")
                HorizontalProgramsRow(programs: vm.kids, style: .landscape)
                    .environmentObject(vm)
                    .environmentObject(coordinator)
            }

            if !vm.recentlyAdded.isEmpty {
                SectionHeader("Recently Added")
                TVHorizontalItemsRow(items: vm.recentlyAdded, isLandscape: false, playDirectly: false)
                    .environmentObject(appState)
                    .environmentObject(coordinator)
            }
        }
    }

    private var topBar: some View {
        HStack {
            Text(customGreeting(for: appState.username))
                .font(.system(size: 44, weight: .bold))
            Spacer()
            if coordinator.activeChannel == nil || coordinator.isFullScreen {
                Button {
                    Task { await performRefresh(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 24, weight: .semibold))
                }
            } else {
                Button {
                    coordinator.returnToFullScreen()
                } label: {
                    Label("Return to Player", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 18, weight: .semibold))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 60)
        .padding(.top, 20)
    }

    private func emptyState(systemImage: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: systemImage).font(.system(size: 100)).foregroundColor(.secondary)
            Text(title).font(.system(size: 44, weight: .bold))
            Text(subtitle)
                .font(.system(size: 26))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            Button("Try Again") {
                Task { await performRefresh(force: true) }
            }
        }
    }

    @MainActor
    private func performRefresh(force: Bool = true) async {
        await vm.refresh(appState: appState, force: force)
    }
}

// MARK: - TV Category Pills Bar

struct TVCategoryPillsBar: View {
    @Binding var selectedCategory: HomeCategory

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(HomeCategory.allCases) { category in
                    TVCategoryPillButton(
                        category: category,
                        isSelected: selectedCategory == category,
                        action: {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                selectedCategory = category
                            }
                        }
                    )
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 12)
        }
    }
}

// MARK: - TV Category Pill Button

struct TVCategoryPillButton: View {
    let category: HomeCategory
    let isSelected: Bool
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: category.iconName)
                    .font(.system(size: 22, weight: .semibold))
                Text(category.rawValue)
                    .font(.system(size: 22, weight: isFocused || isSelected ? .bold : .semibold))
            }
            .foregroundColor(isFocused ? .black : (isSelected ? .white : .white.opacity(0.85)))
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(
                Group {
                    if isFocused {
                        Capsule().fill(Color.white)
                    } else if isSelected {
                        Capsule().fill(category.pillGradient)
                    } else {
                        Capsule().fill(Color.white.opacity(0.12))
                    }
                }
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isFocused ? Color.clear : (isSelected ? Color.white.opacity(0.35) : Color.white.opacity(0.12)),
                        lineWidth: 1
                    )
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .shadow(color: isFocused ? Color.white.opacity(0.35) : Color.clear, radius: 10, y: 3)
            .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isFocused)
        }
        .buttonStyle(TVClearButtonStyle())
        .focused($isFocused)
    }
}

// MARK: - TV Category Detail Content View

struct TVCategoryDetailContentView: View {
    let category: HomeCategory
    let programs: [JFProgram]
    let rowStyle: RowStyle
    let emptyMessage: String

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel
    @EnvironmentObject var coordinator: GlobalPlayerCoordinator

    private var onNowPrograms: [JFProgram] {
        let now = Date()
        return programs.filter { p in
            guard let start = p.startDate, let end = p.endDate else { return false }
            return start <= now && end > now
        }
    }

    private var upcomingPrograms: [JFProgram] {
        let now = Date()
        return programs.filter { p in
            guard let start = p.startDate else { return false }
            return start > now
        }
    }

    private var relatedSeriesWatching: [JFItemDto] {
        guard category == .shows else { return [] }
        return vm.continueWatching.filter { item in
            let type = item.Type.lowercased()
            return type == "series" || type == "episode"
        }
    }

    private var relatedSeriesUpNext: [JFItemDto] {
        guard category == .shows else { return [] }
        return vm.upNext.filter { item in
            let type = item.Type.lowercased()
            return type == "series" || type == "episode"
        }
    }

    private var relatedMoviesWatching: [JFItemDto] {
        guard category == .movies else { return [] }
        return vm.continueWatching.filter { item in
            item.Type.lowercased() == "movie"
        }
    }

    private var relatedRecentMovies: [JFItemDto] {
        guard category == .movies else { return [] }
        return vm.recentlyAdded.filter { item in
            item.Type.lowercased() == "movie"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 48) {
            let hasLibraryContent = !relatedSeriesWatching.isEmpty || !relatedSeriesUpNext.isEmpty || !relatedMoviesWatching.isEmpty || !relatedRecentMovies.isEmpty
            let isCategoryEmpty = programs.isEmpty && !hasLibraryContent

            if isCategoryEmpty {
                emptyCategoryView
            } else {
                // Airing Now Section
                if !onNowPrograms.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Airing Now")
                        HorizontalProgramsRow(
                            programs: onNowPrograms,
                            style: rowStyle == .portrait ? .portrait : .landscapeLarge
                        )
                        .environmentObject(appState)
                        .environmentObject(vm)
                        .environmentObject(coordinator)
                    }
                }

                // Shows Library: Continue Watching Series
                if !relatedSeriesWatching.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Continue Watching Series")
                        TVHorizontalItemsRow(items: relatedSeriesWatching, isLandscape: true, playDirectly: true)
                            .environmentObject(appState)
                            .environmentObject(coordinator)
                    }
                }

                // Shows Library: Up Next Series
                if !relatedSeriesUpNext.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Up Next")
                        TVHorizontalItemsRow(items: relatedSeriesUpNext, isLandscape: true, playDirectly: true)
                            .environmentObject(appState)
                            .environmentObject(coordinator)
                    }
                }

                // Movies Library: Continue Watching Movies
                if !relatedMoviesWatching.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Continue Watching Movies")
                        TVHorizontalItemsRow(items: relatedMoviesWatching, isLandscape: true, playDirectly: true)
                            .environmentObject(appState)
                            .environmentObject(coordinator)
                    }
                }

                // Movies Library: Recently Added Movies
                if !relatedRecentMovies.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Recently Added Movies")
                        TVHorizontalItemsRow(items: relatedRecentMovies, isLandscape: false, playDirectly: false)
                            .environmentObject(appState)
                            .environmentObject(coordinator)
                    }
                }

                // Upcoming Programs Section
                if !upcomingPrograms.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Upcoming \(category.rawValue)")
                        HorizontalProgramsRow(programs: upcomingPrograms, style: rowStyle)
                            .environmentObject(appState)
                            .environmentObject(vm)
                            .environmentObject(coordinator)
                    }
                }

                // If neither onNow nor upcoming split cleanly, display all
                if onNowPrograms.isEmpty && upcomingPrograms.isEmpty && !programs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("All \(category.rawValue)")
                        HorizontalProgramsRow(programs: programs, style: rowStyle)
                            .environmentObject(appState)
                            .environmentObject(vm)
                            .environmentObject(coordinator)
                    }
                }
            }
        }
    }

    private var emptyCategoryView: some View {
        VStack(spacing: 24) {
            Image(systemName: category.iconName)
                .font(.system(size: 80))
                .foregroundColor(category.accentColor.opacity(0.85))

            Text("No \(category.rawValue) Currently Available")
                .font(.system(size: 38, weight: .bold))
                .foregroundColor(.primary)

            Text(emptyMessage)
                .font(.system(size: 26))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 800)

            Button {
                Task { await vm.refresh(appState: appState, force: true) }
            } label: {
                Label("Refresh Guide", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .tint(category.accentColor)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}

// MARK: - TV Recordings (DVR) Category View

struct TVRecordingsCategoryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var coordinator: GlobalPlayerCoordinator
    @StateObject private var viewModel: RecordingsViewModel

    init(appState: AppState) {
        _viewModel = StateObject(wrappedValue: RecordingsViewModel(appState: appState))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 48) {
            if viewModel.isScheduledLoading && viewModel.isRecordedLoading && viewModel.inProgressTimers.isEmpty && viewModel.pastRecordings.isEmpty {
                VStack(spacing: 20) {
                    ProgressView().scaleEffect(1.4)
                    Text("Loading DVR...")
                        .font(.system(size: 26))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
            } else if viewModel.inProgressTimers.isEmpty && viewModel.upcomingTimers.isEmpty && viewModel.scheduledSeriesTimers.isEmpty && viewModel.pastRecordings.isEmpty {
                VStack(spacing: 24) {
                    Image(systemName: "record.circle")
                        .font(.system(size: 80))
                        .foregroundColor(HomeCategory.recordings.accentColor.opacity(0.85))

                    Text("No Recordings or Scheduled Timers")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundColor(.primary)

                    Text("Record upcoming TV shows, movies, or series from the Guide or Live TV player.")
                        .font(.system(size: 26))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 800)

                    Button {
                        Task { await viewModel.fetchAll() }
                    } label: {
                        Label("Refresh DVR", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .tint(HomeCategory.recordings.accentColor)
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
            } else {
                // Past / Completed Recordings
                if !viewModel.pastRecordings.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Recorded")
                        TVHorizontalItemsRow(items: viewModel.pastRecordings, isLandscape: true, playDirectly: true)
                            .environmentObject(appState)
                            .environmentObject(coordinator)
                    }
                }

                // In Progress Timers (Recording Now)
                if !viewModel.inProgressTimers.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Recording Now")
                        TVTimersHorizontalRow(timers: viewModel.inProgressTimers)
                            .environmentObject(appState)
                    }
                }

                // Upcoming Scheduled Episodes & Movies
                if !viewModel.upcomingTimers.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Upcoming Scheduled Recordings")
                        TVTimersHorizontalRow(timers: viewModel.upcomingTimers)
                            .environmentObject(appState)
                    }
                }

                // Series Timers
                if !viewModel.scheduledSeriesTimers.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader("Series Recordings")
                        TVSeriesTimersHorizontalRow(seriesTimers: viewModel.scheduledSeriesTimers)
                            .environmentObject(appState)
                    }
                }
            }
        }
        .task {
            await viewModel.fetchAll()
        }
    }
}

// MARK: - TV Timers Horizontal Row

struct TVTimersHorizontalRow: View {
    let timers: [JFTimer]
    @EnvironmentObject var appState: AppState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 32) {
                ForEach(timers) { timer in
                    TVTimerCard(timer: timer)
                        .environmentObject(appState)
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 16)
        }
    }
}

// MARK: - TV Timer Card

struct TVTimerCard: View {
    let timer: JFTimer
    @EnvironmentObject var appState: AppState
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topTrailing) {
                if let cid = timer.ChannelId {
                    ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                        .frame(width: 300, height: 168.75)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 300, height: 168.75)
                        .overlay(
                            Image(systemName: "tv")
                                .font(.system(size: 40))
                                .foregroundColor(.secondary)
                        )
                }

                if (timer.Status ?? "").lowercased() == "inprogress" {
                    HStack(spacing: 6) {
                        Circle().fill(Color.red).frame(width: 10, height: 10)
                        Text("REC")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.red)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.75))
                    .clipShape(Capsule())
                    .padding(10)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isFocused ? Color.white : Color.clear, lineWidth: 3)
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .animation(.easeOut(duration: 0.18), value: isFocused)

            VStack(alignment: .leading, spacing: 4) {
                Text(timer.Name ?? "Unknown Program")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                if let ch = timer.ChannelName, !ch.isEmpty {
                    Text(ch)
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                if let start = timer.parsedStartDate {
                    Text(formatDate(start))
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 300, alignment: .leading)
        }
        .focusable()
        .focused($isFocused)
    }

    private func formatDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateStyle = .short
        df.timeStyle = .short
        return df.string(from: date)
    }
}

// MARK: - TV Series Timers Horizontal Row

struct TVSeriesTimersHorizontalRow: View {
    let seriesTimers: [JFSeriesTimer]
    @EnvironmentObject var appState: AppState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 32) {
                ForEach(seriesTimers) { timer in
                    TVSeriesTimerCard(timer: timer)
                        .environmentObject(appState)
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 16)
        }
    }
}

// MARK: - TV Series Timer Card

struct TVSeriesTimerCard: View {
    let timer: JFSeriesTimer
    @EnvironmentObject var appState: AppState
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                if let cid = timer.ChannelId {
                    ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                        .frame(width: 300, height: 168.75)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 300, height: 168.75)
                        .overlay(
                            Image(systemName: "tv.badge.wifi")
                                .font(.system(size: 40))
                                .foregroundColor(.secondary)
                        )
                }

                Text("Series")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.75))
                    .clipShape(Capsule())
                    .padding(10)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isFocused ? Color.white : Color.clear, lineWidth: 3)
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .animation(.easeOut(duration: 0.18), value: isFocused)

            VStack(alignment: .leading, spacing: 4) {
                Text(timer.Name ?? "Unknown Series")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                if timer.RecordNewOnly == true {
                    Text("New Episodes Only")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                } else {
                    Text("All Episodes")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 300, alignment: .leading)
        }
        .focusable()
        .focused($isFocused)
    }
}
