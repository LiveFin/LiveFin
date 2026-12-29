//
//  TVProgramView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/18/26.
//

import SwiftUI
import UIKit

struct TVProgramView: View {
    let program: JFProgram
    @ObservedObject var appState: AppState
    @EnvironmentObject var coordinator: GlobalPlayerCoordinator
    @StateObject private var vm: ProgramViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var vodItemToPlay: JFItemDto? = nil
    @State private var backdropImage: UIImage? = nil

    init(program: JFProgram, appState: AppState) {
        self.program = program
        self.appState = appState
        _vm = StateObject(wrappedValue: ProgramViewModel(program: program, appState: appState))
    }

    /// True while the global live player is minimized into the top-trailing PiP overlay.
    private var isPiPVisible: Bool {
        coordinator.activeChannel != nil && !coordinator.isFullScreen
    }

    private var isRecordingScheduled: Bool {
        program.timerId != nil || program.seriesTimerId != nil
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 56) {
                heroSection

                if vm.isLoadingUpcoming && vm.displayedUpcoming.isEmpty {
                    VStack(alignment: .leading, spacing: 24) {
                        sectionHeader("Upcoming Airings")
                        TVUpcomingSkeletonShelf()
                    }
                } else if !vm.displayedUpcoming.isEmpty {
                    upcomingSection
                }

                if vm.isLoadingRelated && vm.relatedPrograms.isEmpty {
                    VStack(alignment: .leading, spacing: 24) {
                        sectionHeader("Related")
                        TVRelatedSkeletonShelf()
                    }
                } else if !vm.relatedPrograms.isEmpty {
                    relatedSection
                }
            }
            .padding(.bottom, 100)
        }
        .background {
            backdropView
                .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .environmentObject(appState)
        .task(id: program.airingKey) {
            vm.onAppear()
            loadBackdropImage()
            await vm.load()
        }
        .fullScreenCover(item: $vodItemToPlay) { item in
            TVPlanktonPlayerView(playlist: [item], startIndex: 0)
                .environmentObject(appState)
        }
        .alert("Playback Error", isPresented: Binding(
            get: { vm.playbackErrorMessage != nil },
            set: { if !$0 { vm.playbackErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { vm.playbackErrorMessage = nil }
        } message: {
            Text(vm.playbackErrorMessage ?? "")
        }
        .onExitCommand { dismiss() }
    }

    // MARK: - Ambient Backdrop

    private var backdropView: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07)

            if let backdropImage {
                GeometryReader { geo in
                    Image(uiImage: backdropImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 64)
                        .opacity(0.42)
                        .clipped()
                }
            }

            LinearGradient(
                colors: [
                    Color.black.opacity(0.35),
                    Color.black.opacity(0.68),
                    Color.black.opacity(0.95)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [
                    Color.black.opacity(0.75),
                    Color.black.opacity(0.35),
                    Color.black.opacity(0.2)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    private func loadBackdropImage() {
        guard let url = TVProgramImageURLBuilder.primaryURL(
            programId: program.id,
            maxWidth: 900,
            appState: appState
        ) else {
            return
        }

        if let cached = ImageCacheManager.shared.imageIfCached(for: url) {
            backdropImage = cached
            return
        }

        ImageCacheManager.shared.load(url) { image in
            if let image {
                withAnimation(.easeInOut(duration: 0.3)) {
                    backdropImage = image
                }
            }
        }
    }

    // MARK: - Hero Section

    private var heroSection: some View {
        HStack(alignment: .top, spacing: 48) {
            TVProgramHeroArtwork(
                program: program,
                isLandscapeHint: !program.isLikelyMovie || vm.effectivePrimaryImageIsLandscape,
                channelId: vm.effectiveChannelId,
                progressRatio: vm.progressRatio,
                isRecording: isRecordingScheduled
            )

            VStack(alignment: .leading, spacing: 18) {
                // Keep upper header elements clear of the floating top-trailing PiP window.
                VStack(alignment: .leading, spacing: 16) {
                    if hasStatusBadges {
                        statusBadgesRow
                    }

                    Text(program.name)
                        .font(.system(size: 52, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if let subtitle = vm.primarySubtitleLine() {
                        Text(subtitle)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(2)
                    }

                    metadataRow
                }
                .padding(.trailing, isPiPVisible ? 440 : 0)

                let chips = vm.chips()
                if !chips.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(chips, id: \.self) { chip in
                            Text(chip)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundColor(.white.opacity(0.88))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.12))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                                )
                                .clipShape(Capsule())
                        }
                    }
                }

                HStack(spacing: 24) {
                    Button {
                        handlePlayAction()
                    } label: {
                        Label(
                            vm.isLive ? "Play" : "Watch Channel",
                            systemImage: vm.isLive ? "play.fill" : "tv.fill"
                        )
                        .font(.system(size: 25, weight: .semibold))
                        .padding(.horizontal, 36)
                        .padding(.vertical, 14)
                    }
                }
                .padding(.top, 6)

                if let overview = program.overview?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 25))
                        .foregroundColor(.white.opacity(0.76))
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 1050, alignment: .leading)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 80)
        .padding(.top, 48)
        .focusSection()
    }

    private var hasStatusBadges: Bool {
        vm.isLive || vm.showNew || (program.isPremiere == true) || isRecordingScheduled
    }

    private var statusBadgesRow: some View {
        HStack(spacing: 12) {
            if vm.isLive {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 12, height: 12)
                    Text("LIVE")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.28))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.red.opacity(0.6), lineWidth: 1)
                )
                .clipShape(Capsule())
            }

            if vm.showNew {
                Text("NEW")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.85))
                    .clipShape(Capsule())
            } else if program.isPremiere == true {
                Text("PREMIERE")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.purple.opacity(0.85))
                    .clipShape(Capsule())
            }

            if isRecordingScheduled {
                HStack(spacing: 6) {
                    Image(systemName: "record.circle.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.red)
                    Text(vm.isLive ? "RECORDING" : "SCHEDULED")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white.opacity(0.92))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.14))
                .clipShape(Capsule())
            }
        }
    }

    private var metadataRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                channelBadgeView
                if !formattedAiringSchedule.isEmpty {
                    Text("•")
                        .foregroundColor(.white.opacity(0.45))
                    scheduleTextView
                }
                ratingBadgeView
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) {
                    channelBadgeView
                    ratingBadgeView
                }
                if !formattedAiringSchedule.isEmpty {
                    scheduleTextView
                }
            }
        }
    }

    @ViewBuilder
    private var channelBadgeView: some View {
        if let channelId = vm.effectiveChannelId {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.1))
                    ChannelImageView(
                        baseUrl: appState.serverURL,
                        apiKey: appState.apiKey,
                        channelId: channelId
                    )
                    .frame(width: 34, height: 34)
                }
                .frame(width: 44, height: 44)

                Text(vm.channelName)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
                    .fixedSize(horizontal: true, vertical: false)
            }
        } else {
            Text(vm.channelName)
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(.white.opacity(0.92))
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var scheduleTextView: some View {
        Text(formattedAiringSchedule)
            .font(.system(size: 23, weight: .medium))
            .foregroundColor(.white.opacity(0.78))
            .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private var ratingBadgeView: some View {
        if let rating = program.officialRating, !rating.isEmpty {
            Text(rating)
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(.white.opacity(0.92))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.18))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    /// Formats the airing date and time window with uniform bullet spacing.
    private var formattedAiringSchedule: String {
        guard let start = program.startDate else { return "" }
        let end: Date? = {
            if let endDate = program.endDate { return endDate }
            if let ticks = program.runTimeTicks {
                return start.addingTimeInterval(Double(ticks) / 10_000_000.0)
            }
            return nil
        }()

        let dateText = TVProgramScheduleFormatter.dayLabel(for: start)
        let startTime = start.formatted(date: .omitted, time: .shortened)

        if let end {
            let endTime = end.formatted(date: .omitted, time: .shortened)
            return "\(dateText)  •  \(startTime) – \(endTime)"
        }
        return "\(dateText)  •  \(startTime)"
    }

    private func handlePlayAction() {
        if let channelId = vm.effectiveChannelId {
            let channel = JFChannel(id: channelId, name: vm.channelName)
            coordinator.startChannelPlayback(channel, appState: appState, fullScreen: true)
        } else {
            // Close the live PiP before starting on-demand playback
            coordinator.closePlayback(appState: appState)
            let dict: [String: Any] = [
                "Id": program.id,
                "Name": program.name,
                "Type": "Program"
            ]
            if let data = try? JSONSerialization.data(withJSONObject: dict),
               let dto = try? JSONDecoder().decode(JFItemDto.self, from: data) {
                self.vodItemToPlay = dto
            }
        }
    }

    // MARK: - Upcoming Airings Shelf

    private var upcomingSection: some View {
        VStack(alignment: .leading, spacing: 24) {
            sectionHeader("Upcoming Airings")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .center, spacing: 32) {
                    ForEach(vm.displayedUpcoming, id: \.airingKey) { upcoming in
                        NavigationLink(
                            destination: TVProgramView(program: upcoming, appState: appState)
                                .environmentObject(appState)
                                .environmentObject(coordinator)
                        ) {
                            TVUpcomingAiringCard(
                                program: upcoming,
                                referenceName: vm.program.name
                            )
                            .environmentObject(appState)
                        }
                        .buttonStyle(.card)
                        .onAppear {
                            if upcoming.airingKey == vm.displayedUpcoming.last?.airingKey {
                                Task { await vm.fetchNextUpcomingPage() }
                            }
                        }
                    }

                    if vm.isLoadingMoreUpcoming {
                        ProgressView()
                            .padding(.horizontal, 24)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 32)
            }
            .padding(.vertical, -18)
        }
        .focusSection()
    }

    // MARK: - Related Programs Shelf

    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: 24) {
            sectionHeader("Related")

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(vm.relatedPrograms) { related in
                        VStack(alignment: .leading, spacing: 14) {
                            // Keep NavigationLink + `.card` on the image container alone so text
                            // below stays crisp and avoids 3D parallax distortion or card gray boxes.
                            NavigationLink(
                                destination: TVProgramView(program: related, appState: appState)
                                    .environmentObject(appState)
                                    .environmentObject(coordinator)
                            ) {
                                TVRelatedProgramCardImage(
                                    program: related,
                                    loadImages: vm.loadRelatedImages
                                )
                                .environmentObject(appState)
                            }
                            .buttonStyle(.card)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(related.name)
                                    .font(.system(size: 25, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)

                                if let subtitle = relatedCardSubtitle(for: related) {
                                    Text(subtitle)
                                        .font(.system(size: 20))
                                        .foregroundColor(.white.opacity(0.65))
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: TVRelatedProgramCardImage.cardWidth, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 36)
            }
            .padding(.vertical, -20)
        }
        .focusSection()
    }

    private func relatedCardSubtitle(for related: JFProgram) -> String? {
        if let episode = related.episodeTitle, !episode.isEmpty, !related.isLikelyMovie {
            if let s = related.parentIndexNumber, let e = related.indexNumber {
                return String(format: "S%02dE%02d • %@", s, e, episode)
            }
            return episode
        }

        var parts: [String] = []
        if let channel = related.channelName, !channel.isEmpty {
            parts.append(channel)
        } else if let channelId = related.channelId,
                  let cached = appState.channelNames[channelId],
                  !cached.isEmpty {
            parts.append(cached)
        }

        if let start = related.startDate {
            parts.append(TVProgramScheduleFormatter.compactStartLabel(for: start))
        }

        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 38, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 80)
    }
}

// MARK: - Image URL & Schedule Formatting Helpers

private enum TVProgramImageURLBuilder {
    static func primaryURL(programId: String, maxWidth: Int, appState: AppState) -> URL? {
        guard !appState.serverURL.isEmpty, !appState.apiKey.isEmpty else { return nil }
        let base = appState.serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var components = URLComponents(string: "\(base)/Items/\(programId)/Images/Primary")
        components?.queryItems = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "ApiKey", value: appState.apiKey)
        ]
        return components?.url
    }

    static func fallbackSymbol(for program: JFProgram) -> String {
        if program.isSports { return "sportscourt" }
        if program.isNews { return "newspaper" }
        if program.isLikelyMovie { return "film" }
        return "tv"
    }
}

private enum TVProgramScheduleFormatter {
    static func dayLabel(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        }
        if calendar.isDateInTomorrow(date) {
            return "Tomorrow"
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    static func airingWindow(start: Date, end: Date?) -> String {
        let day = dayLabel(for: start)
        let startTime = start.formatted(date: .omitted, time: .shortened)
        if let end {
            let endTime = end.formatted(date: .omitted, time: .shortened)
            return "\(day) • \(startTime) – \(endTime)"
        }
        return "\(day) • \(startTime)"
    }

    static func compactStartLabel(for start: Date) -> String {
        let calendar = Calendar.current
        let time = start.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(start) {
            return time
        }
        if calendar.isDateInTomorrow(start) {
            return "Tomorrow \(time)"
        }
        let day = start.formatted(.dateTime.month(.abbreviated).day())
        return "\(day), \(time)"
    }
}

// MARK: - Hero Artwork View

/// Displays the program's artwork in a frame tailored to its actual aspect ratio so
/// 16:9 broadcast thumbnails fill a landscape card cleanly without portrait letterbox bars,
/// while true 2:3 movie posters render in a classic vertical poster frame.
private struct TVProgramHeroArtwork: View {
    let program: JFProgram
    let isLandscapeHint: Bool
    let channelId: String?
    let progressRatio: Double?
    let isRecording: Bool

    @EnvironmentObject private var appState: AppState
    @State private var uiImage: UIImage? = nil
    @State private var hasFailed: Bool = false

    private var useLandscapeFrame: Bool {
        if let uiImage, uiImage.size.height > 0 {
            return (uiImage.size.width / uiImage.size.height) >= 0.95
        }
        return isLandscapeHint
    }

    private var frameWidth: CGFloat {
        useLandscapeFrame ? 460 : 300
    }

    private var frameHeight: CGFloat {
        useLandscapeFrame ? 259 : 450
    }

    /// True when the loaded image is roughly square, where `scaledToFit` over a blurred
    /// backdrop prevents cropping logos or square show art.
    private var isNearlySquareImage: Bool {
        guard let uiImage, uiImage.size.height > 0 else { return false }
        let ratio = uiImage.size.width / uiImage.size.height
        return ratio >= 0.85 && ratio <= 1.18
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color(white: 0.14)

            if let uiImage {
                if isNearlySquareImage {
                    ZStack {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: frameWidth, height: frameHeight)
                            .blur(radius: 24)
                            .opacity(0.65)
                            .clipped()

                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: frameWidth, height: frameHeight)
                    }
                } else {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: frameWidth, height: frameHeight)
                        .clipped()
                }
            } else if hasFailed {
                fallbackArtwork
            } else {
                ProgressView()
                    .frame(width: frameWidth, height: frameHeight)
            }

            if let progress = progressRatio, progress > 0, progress < 1 {
                VStack(spacing: 0) {
                    Spacer()
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.75)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 44)
                    .overlay(alignment: .bottomLeading) {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.28))
                                .frame(width: frameWidth - 32, height: 6)
                            Capsule()
                                .fill(isRecording ? Color.red : Color.white)
                                .frame(width: max(8, (frameWidth - 32) * progress), height: 6)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                    }
                }
            }
        }
        .frame(width: frameWidth, height: frameHeight)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 10)
        .task(id: program.id) {
            await loadArtwork()
        }
    }

    @ViewBuilder
    private var fallbackArtwork: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.18), Color(white: 0.1)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let channelId {
                ChannelImageView(
                    baseUrl: appState.serverURL,
                    apiKey: appState.apiKey,
                    channelId: channelId
                )
                .frame(width: min(frameWidth * 0.55, 180), height: min(frameHeight * 0.55, 140))
            } else {
                Image(systemName: TVProgramImageURLBuilder.fallbackSymbol(for: program))
                    .font(.system(size: 64, weight: .medium))
                    .foregroundColor(.white.opacity(0.4))
            }
        }
        .frame(width: frameWidth, height: frameHeight)
    }

    private func loadArtwork() async {
        guard let url = TVProgramImageURLBuilder.primaryURL(
            programId: program.id,
            maxWidth: 1000,
            appState: appState
        ) else {
            hasFailed = true
            return
        }

        if let cached = ImageCacheManager.shared.imageIfCached(for: url) {
            uiImage = cached
            hasFailed = false
            return
        }

        await withCheckedContinuation { continuation in
            ImageCacheManager.shared.load(url) { image in
                if let image {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        uiImage = image
                        hasFailed = false
                    }
                } else {
                    hasFailed = true
                }
                continuation.resume()
            }
        }
    }
}

// MARK: - Upcoming Airing Card

private struct TVUpcomingAiringCard: View {
    let program: JFProgram
    let referenceName: String

    @EnvironmentObject private var appState: AppState
    @State private var fetchedChannelName: String? = nil

    static let cardWidth: CGFloat = 460
    static let cardHeight: CGFloat = 140

    private var hasDifferentTitle: Bool {
        program.name.caseInsensitiveCompare(referenceName) != .orderedSame
    }

    private var episodeSummary: String? {
        var parts: [String] = []
        if let s = program.parentIndexNumber, let e = program.indexNumber {
            parts.append(String(format: "S%02dE%02d", s, e))
        }
        if let ep = program.episodeTitle, !ep.isEmpty {
            parts.append(ep)
        } else if let series = program.seriesName, !series.isEmpty, series != program.name {
            parts.append(series)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private var scheduleText: String? {
        guard let start = program.startDate else { return nil }
        let end = program.endDate ?? (program.runTimeSeconds > 0 ? start.addingTimeInterval(program.runTimeSeconds) : nil)
        return TVProgramScheduleFormatter.airingWindow(start: start, end: end)
    }

    private var displayChannelName: String? {
        if let name = program.channelName, !name.isEmpty { return name }
        if let id = program.channelId, let cached = appState.channelNames[id], !cached.isEmpty { return cached }
        return fetchedChannelName
    }

    private var showNewBadge: Bool {
        let notRepeat = (program.isRepeat == false) || (program.isRepeat == nil)
        let hasEpisodeOrSeries = (program.episodeTitle?.isEmpty == false)
            || (program.seriesName?.isEmpty == false)
            || (program.parentIndexNumber != nil)
        return notRepeat && hasEpisodeOrSeries
    }

    private var isRecordingScheduled: Bool {
        program.timerId != nil || program.seriesTimerId != nil
    }

    /// Always promotes a strong primary headline so movie re-airings (which lack an episode
    /// subtitle) highlight their airing time prominently instead of rendering only dim captions.
    private var primaryLine: String {
        if hasDifferentTitle {
            return program.name
        }
        if let episodeSummary {
            return episodeSummary
        }
        return scheduleText ?? program.name
    }

    private var secondaryLine: String? {
        if hasDifferentTitle {
            return episodeSummary ?? scheduleText
        }
        if episodeSummary != nil {
            return scheduleText
        }
        return displayChannelName
    }

    private var tertiaryChannelLine: String? {
        if hasDifferentTitle || episodeSummary != nil {
            return displayChannelName
        }
        return nil
    }

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.08))

                if let channelId = program.channelId {
                    ChannelImageView(
                        baseUrl: appState.serverURL,
                        apiKey: appState.apiKey,
                        channelId: channelId
                    )
                    .frame(width: 56, height: 56)
                } else {
                    Image(systemName: "tv")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 74, height: 74)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(primaryLine)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)

                    if showNewBadge {
                        Text("NEW")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.blue)
                            .clipShape(Capsule())
                    }

                    if isRecordingScheduled {
                        Image(systemName: "record.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.red)
                    }
                }

                if let secondaryLine, !secondaryLine.isEmpty {
                    Text(secondaryLine)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                        .lineLimit(1)
                }

                if let tertiaryChannelLine, !tertiaryChannelLine.isEmpty {
                    Text(tertiaryChannelLine)
                        .font(.system(size: 18))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white.opacity(0.5))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(width: Self.cardWidth, height: Self.cardHeight)
        .background(Color(white: 0.14))
        .task(id: program.channelId) {
            await fetchMissingChannelName()
        }
    }

    private func fetchMissingChannelName() async {
        guard let channelId = program.channelId else { return }
        if program.channelName?.isEmpty == false { return }
        if appState.channelNames[channelId] != nil { return }
        guard !appState.serverURL.isEmpty,
              let url = URL(string: appState.serverURL)?.appendingPathComponent("/LiveTv/Channels/\(channelId)") else {
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if !appState.accessToken.isEmpty {
            request.setValue(appState.getAuthorizationHeader(), forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let name = obj["Name"] as? String, !name.isEmpty {
                appState.channelNames[channelId] = name
                fetchedChannelName = name
            }
        } catch {
        }
    }
}

// MARK: - Related Program Card Image

private struct TVRelatedProgramCardImage: View {
    let program: JFProgram
    let loadImages: Bool

    @EnvironmentObject private var appState: AppState
    @State private var uiImage: UIImage? = nil
    @State private var hasFailed: Bool = false

    static let cardWidth: CGFloat = 380
    static let cardHeight: CGFloat = 214

    private var isLandscapeImage: Bool {
        guard let uiImage, uiImage.size.height > 0 else { return true }
        return (uiImage.size.width / uiImage.size.height) >= 1.15
    }

    private var liveProgress: Double? {
        guard let start = program.startDate else { return nil }
        let end = program.endDate ?? (program.runTimeSeconds > 0 ? start.addingTimeInterval(program.runTimeSeconds) : nil)
        guard let end, start <= Date(), Date() <= end else { return nil }
        let total = end.timeIntervalSince(start)
        guard total > 1 else { return nil }
        return min(max(Date().timeIntervalSince(start) / total, 0), 1)
    }

    var body: some View {
        ZStack {
            Color(white: 0.14)

            if let uiImage {
                if isLandscapeImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: Self.cardWidth, height: Self.cardHeight)
                        .clipped()
                } else {
                    ZStack {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: Self.cardWidth, height: Self.cardHeight)
                            .blur(radius: 24)
                            .opacity(0.6)
                            .clipped()

                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: Self.cardWidth, height: Self.cardHeight)
                    }
                }
            } else if hasFailed || !loadImages {
                placeholderView
            } else {
                ProgressView()
            }

            if let progress = liveProgress {
                VStack {
                    HStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                            Text("LIVE")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.7)))
                        Spacer()
                    }
                    .padding(12)

                    Spacer()

                    if progress > 0, progress < 1 {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.black.opacity(0.45))
                                .frame(width: Self.cardWidth - 24, height: 5)
                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(6, (Self.cardWidth - 24) * progress), height: 5)
                        }
                        .padding(.bottom, 10)
                    }
                }
            }
        }
        .frame(width: Self.cardWidth, height: Self.cardHeight)
        .clipped()
        .task(id: "\(program.id)-\(loadImages)") {
            guard loadImages else { return }
            await fetchImage()
        }
    }

    private var placeholderView: some View {
        VStack(spacing: 10) {
            Image(systemName: TVProgramImageURLBuilder.fallbackSymbol(for: program))
                .font(.system(size: 42, weight: .medium))
                .foregroundColor(.white.opacity(0.45))
            Text(program.name)
                .font(.system(size: 20, weight: .medium))
                .foregroundColor(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 18)
        }
        .frame(width: Self.cardWidth, height: Self.cardHeight)
    }

    private func fetchImage() async {
        guard let url = TVProgramImageURLBuilder.primaryURL(
            programId: program.id,
            maxWidth: 800,
            appState: appState
        ) else {
            hasFailed = true
            return
        }

        if let cached = ImageCacheManager.shared.imageIfCached(for: url) {
            uiImage = cached
            hasFailed = false
            return
        }

        await withCheckedContinuation { continuation in
            ImageCacheManager.shared.load(url) { image in
                if let image {
                    uiImage = image
                    hasFailed = false
                } else {
                    hasFailed = true
                }
                continuation.resume()
            }
        }
    }
}

// MARK: - TV Skeleton Shelves

private struct TVUpcomingSkeletonShelf: View {
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 32) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .frame(
                            width: TVUpcomingAiringCard.cardWidth,
                            height: TVUpcomingAiringCard.cardHeight
                        )
                }
            }
            .padding(.horizontal, 80)
        }
    }
}

private struct TVRelatedSkeletonShelf: View {
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 40) {
                ForEach(0..<4, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 14) {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                            .frame(
                                width: TVRelatedProgramCardImage.cardWidth,
                                height: TVRelatedProgramCardImage.cardHeight
                            )
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 240, height: 22)
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                            .frame(width: 160, height: 18)
                    }
                }
            }
            .padding(.horizontal, 80)
        }
    }
}
