//
//  HomeViewComponents.swift
//  LiveFin
//
//  Created by KPGamingz on 7/18/26.
//

import SwiftUI

// MARK: - Dynamic Greeting Helper

/// Calculates the Gregorian Easter Sunday for any given year.
private func easterDate(for year: Int) -> (month: Int, day: Int)? {
    let a = year % 19
    let b = year / 100
    let c = year % 100
    let d = b / 4
    let e = b % 4
    let f = (b + 8) / 25
    let g = (b - f + 1) / 3
    let h = (19 * a + b - d - g + 15) % 30
    let i = c / 4
    let k = c % 4
    let l = (32 + 2 * e + 2 * i - h - k) % 7
    let m = (a + 11 * h + 22 * l) / 451
    let month = (h + l - 7 * m + 114) / 31
    let day = ((h + l - 7 * m + 114) % 31) + 1
    return (month, day)
}

/// Generates a personalized greeting based on time of day or major holidays.
/// Shared across iOS and tvOS targets via HomeViewComponents.
func customGreeting(for username: String, date: Date = Date()) -> String {
    let calendar = Calendar.current
    let month = calendar.component(.month, from: date)
    let day = calendar.component(.day, from: date)
    let year = calendar.component(.year, from: date)
    let weekday = calendar.component(.weekday, from: date) // 1 = Sun, 2 = Mon, ..., 5 = Thu
    let hour = calendar.component(.hour, from: date)

    // Easter & Good Friday
    if let easter = easterDate(for: year) {
        if month == easter.month && day == easter.day {
            return "Happy Easter, \(username)!"
        }
        if let easterDateComponents = DateComponents(calendar: calendar, year: year, month: easter.month, day: easter.day).date,
           let goodFridayDate = calendar.date(byAdding: .day, value: -2, to: easterDateComponents) {
            let gfMonth = calendar.component(.month, from: goodFridayDate)
            let gfDay = calendar.component(.day, from: goodFridayDate)
            if month == gfMonth && day == gfDay {
                return "Have a blessed Good Friday, \(username)!"
            }
        }
    }

    // Holiday Greetings
    switch (month, day) {
    case (1, 1):
        return "Happy New Year, \(username)!"
    case (1, 15...21) where weekday == 2:
        return "Happy MLK Jr. Day, \(username)!"
    case (2, 2):
        return "Happy Groundhog Day, \(username)!"
    case (2, 14):
        return "Happy Valentine's Day, \(username)!"
    case (2, 15...21) where weekday == 2:
        return "Happy Presidents' Day, \(username)!"
    case (3, 17):
        return "Happy St. Patrick's Day, \(username)!"
    case (4, 1):
        return "Happy April Fools' Day, \(username)!"
    case (4, 22):
        return "Happy Earth Day, \(username)!"
    case (5, 5):
        return "Happy Cinco de Mayo, \(username)!"
    case (5, 8...14) where weekday == 1:
        return "Happy Mother's Day, \(username)!"
    case (5, 25...31) where weekday == 2:
        return "Happy Memorial Day, \(username)!"
    case (6, 15...21) where weekday == 1:
        return "Happy Father's Day, \(username)!"
    case (6, 19):
        return "Happy Juneteenth, \(username)!"
    case (7, 4):
        return "Happy 4th of July, \(username)!"
    case (9, 1...7) where weekday == 2:
        return "Happy Labor Day, \(username)!"
    case (10, 8...14) where weekday == 2:
        return "Happy Indigenous Peoples' Day, \(username)!"
    case (10, 31):
        return "Happy Halloween, \(username)!"
    case (11, 11):
        return "Happy Veterans Day, \(username)!"
    case (11, 22...28) where weekday == 5:
        return "Happy Thanksgiving, \(username)!"
    case (12, 24):
        return "Merry Christmas Eve, \(username)!"
    case (12, 25):
        return "Merry Christmas, \(username)!"
    case (12, 26):
        return "Happy Kwanzaa, \(username)!"
    case (12, 31):
        return "Happy New Year's Eve, \(username)!"
    default:
        break
    }

    // Time of Day Greetings
    switch hour {
    case 5..<12:
        return "Good Morning, \(username)!"
    case 12..<17:
        return "Good Afternoon, \(username)!"
    case 17..<22:
        return "Good Evening, \(username)!"
    default:
        return "Good Night, \(username)!"
    }
}

// MARK: - TV Plain Card Button Style
#if os(tvOS)
/// Removes the grey background of the default tvOS `.card` style while preserving the standard focus scaling animation.
struct TVPlainCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .animation(.easeOut(duration: 0.2), value: isFocused)
    }
}
#endif

// MARK: - Cross-Platform Helpers

extension Color {
    /// Provides a safe fallback for tvOS since `UIColor.secondarySystemBackground` is iOS-only.
    static var homeSecondaryBackground: Color {
        #if os(tvOS)
        return Color.gray.opacity(0.2)
        #else
        return Color(UIColor.secondarySystemBackground)
        #endif
    }
}

/// A localized stream context to prevent ambiguous type collisions with other media views.
struct HomeStreamContext: Identifiable {
    let id = UUID()
    let playlist: [JFItemDto]
    let startIndex: Int
}

// MARK: - Section Header

struct SectionHeader: View {
    let title: String
    let bottomPadding: CGFloat?

    init(_ title: String, bottomPadding: CGFloat? = nil) {
        self.title = title
        self.bottomPadding = bottomPadding
    }

    var body: some View {
        Text(title)
            #if os(tvOS)
            .font(.system(size: 36, weight: .bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 60)
            .padding(.bottom, bottomPadding ?? 12)
            #else
            .font(.title2).bold()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, bottomPadding ?? 4)
            #endif
    }
}

// MARK: - Row Style

enum RowStyle: Hashable {
    case landscape
    case landscapeLarge // Added for larger "On Now" content
    case portrait
}

private func estimatedGlyphWidth(of text: String) -> Double {
    var score = 0.0
    for scalar in text.unicodeScalars {
        switch scalar {
        case "W", "M", "@", "%", "&", "w", "m":
            score += 1.4
        case "A"..."Z", "0"..."9":
            score += 1.15
        case "i", "l", "I", "1", "!", ".", ",", ":", ";", "'", "|", " ", "t", "f", "j", "r":
            score += 0.55
        default:
            score += scalar.value > 0x02FF ? 1.5 : 1.0
        }
    }
    return score
}

// MARK: - Array Helper

extension Array where Element == JFProgram {
    func prefixed(_ n: Int) -> [JFProgram] { Array(self.prefix(n)) }
}

// MARK: - Horizontal Programs Row

struct HorizontalProgramsRow: View {
    let programs: [JFProgram]
    let style: RowStyle
    var horizontalPadding: CGFloat? = nil
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vm: HomeViewModel

    private struct HeightSample: Identifiable {
        let id: String
        let effectiveStyle: RowStyle
        let title: String
        let hasSubtitle: Bool
    }

    /// Pre-computes lightweight layout skeletons representing the tallest card configurations
    /// across all items in `programs` (including off-screen items in `LazyHStack`) so
    /// `ScrollView(.horizontal)` reserves the full vertical height from initial layout.
    private var heightSamples: [HeightSample] {
        guard !programs.isEmpty else { return [] }

        struct BucketKey: Hashable {
            let effectiveStyle: RowStyle
            let hasSubtitle: Bool
        }

        var buckets: [BucketKey: [String]] = [:]
        for program in programs {
            let eff = ProgramCard.effectiveStyle(for: program, requestedStyle: style)
            let hasSub = ProgramCard.hasSubtitle(for: program)
            buckets[BucketKey(effectiveStyle: eff, hasSubtitle: hasSub), default: []].append(program.name)
        }

        var samples: [HeightSample] = []
        for (key, titles) in buckets {
            let wrapThreshold: Double = {
                switch key.effectiveStyle {
                case .portrait: return 10.5
                case .landscape: return 18.5
                case .landscapeLarge: return 30.0
                }
            }()

            let sortedTitles = titles.sorted { estimatedGlyphWidth(of: $0) > estimatedGlyphWidth(of: $1) }
            let topTitles = Array(sortedTitles.prefix(3))
            let maxScore = topTitles.first.map(estimatedGlyphWidth(of:)) ?? 0

            for (idx, t) in topTitles.enumerated() {
                samples.append(
                    HeightSample(
                        id: "\(key.effectiveStyle)_\(key.hasSubtitle)_\(idx)",
                        effectiveStyle: key.effectiveStyle,
                        title: t,
                        hasSubtitle: key.hasSubtitle
                    )
                )
            }

            if maxScore >= wrapThreshold {
                samples.append(
                    HeightSample(
                        id: "\(key.effectiveStyle)_\(key.hasSubtitle)_twoline",
                        effectiveStyle: key.effectiveStyle,
                        title: "Ag\nAg",
                        hasSubtitle: key.hasSubtitle
                    )
                )
            }
        }
        return samples
    }

    @ViewBuilder
    private var rowHeightReference: some View {
        ZStack(alignment: .topLeading) {
            ForEach(heightSamples) { sample in
                let size = ProgramCard.imageSize(for: sample.effectiveStyle)
                VStack(alignment: .leading, spacing: ProgramCard.cardOuterSpacing) {
                    Color.clear
                        .frame(width: size.width, height: size.height)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(sample.title)
                            .font(ProgramCard.headlineFont)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: size.width, alignment: .leading)

                        if sample.hasSubtitle {
                            Text("S01E01 • Episode")
                                .font(ProgramCard.subheadlineFont)
                                .lineLimit(1)
                                .frame(width: size.width, alignment: .leading)
                        }

                        HStack(spacing: 5) {
                            Color.clear
                                .frame(width: ProgramCard.channelLogoSize, height: ProgramCard.channelLogoSize)
                            Text("Channel • 12:00 PM")
                                .font(ProgramCard.footerFont)
                                .lineLimit(1)
                        }
                        .frame(width: size.width, alignment: .leading)
                    }
                }
                .padding(.bottom, ProgramCard.programCardBottomPadding)
            }
        }
        .padding(.top, rowTopPadding)
        .padding(.bottom, rowBottomPadding)
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                rowHeightReference
                    .fixedSize(horizontal: true, vertical: true)
                    .frame(width: 1, alignment: .topLeading)
                    .clipped()
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                LazyHStack(alignment: .top, spacing: rowSpacing) {
                    ForEach(Array(programs.enumerated()), id: \.offset) { index, program in
                        #if os(tvOS)
                        NavigationLink(destination: TVProgramView(program: program, appState: appState)
                            .environmentObject(appState)
                            .environmentObject(vm)) {
                            ProgramCard(program: program, style: style)
                                .environmentObject(appState)
                                .environmentObject(vm)
                        }
                        .buttonStyle(TVPlainCardButtonStyle())
                        #else
                        NavigationLink(destination: ProgramView(program: program, appState: appState)
                            .environmentObject(appState)
                            .environmentObject(vm)) {
                            ProgramCard(program: program, style: style)
                                .environmentObject(appState)
                                .environmentObject(vm)
                        }
                        .buttonStyle(.plain)
                        #endif
                    }
                }
                .padding(.horizontal, horizontalPadding ?? rowHorizontalPadding)
                .padding(.top, rowTopPadding)
                .padding(.bottom, rowBottomPadding)
            }
        }
        .padding(.vertical, rowScrollNegativePadding)
    }

    private var rowHorizontalPadding: CGFloat {
        #if os(tvOS)
        60
        #else
        16
        #endif
    }

    private var rowSpacing: CGFloat {
        #if os(tvOS)
        40
        #else
        12
        #endif
    }

    private var rowTopPadding: CGFloat {
        #if os(tvOS)
        40
        #else
        4
        #endif
    }

    private var rowBottomPadding: CGFloat {
        #if os(tvOS)
        40
        #else
        8
        #endif
    }

    private var rowScrollNegativePadding: CGFloat {
        #if os(tvOS)
        -40
        #else
        0
        #endif
    }
}

// MARK: - Horizontal Channels Row

struct HorizontalChannelsRow: View {
    let channels: [JFChannel]
    @EnvironmentObject private var appState: AppState
    #if os(tvOS)
    @EnvironmentObject private var coordinator: GlobalPlayerCoordinator
    #endif

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .center, spacing: channelSpacing) {
                ForEach(Array(channels.enumerated()), id: \.offset) { index, channel in
                    #if os(tvOS)
                    Button {
                        coordinator.startChannelPlayback(channel, appState: appState, fullScreen: true)
                    } label: {
                        channelCardContent(for: channel, index: index)
                    }
                    .buttonStyle(TVPlainCardButtonStyle())
                    #else
                    NavigationLink(destination: ChannelDetailView(channel: channel.asLiveDto(baseURL: appState.serverURL))) {
                        channelCardContent(for: channel, index: index)
                    }
                    .buttonStyle(.plain)
                    #endif
                }
            }
            .padding(.horizontal, channelHorizontalPadding)
            .padding(.vertical, channelVerticalPadding)
            .frame(minHeight: rowMinHeight)
        }
    }

    private var channelHorizontalPadding: CGFloat {
        #if os(tvOS)
        60
        #else
        16
        #endif
    }

    private var channelVerticalPadding: CGFloat {
        #if os(tvOS)
        16
        #else
        6
        #endif
    }

    private var channelSpacing: CGFloat {
        #if os(tvOS)
        28
        #else
        12
        #endif
    }
    private var rowMinHeight: CGFloat {
        #if os(tvOS)
        260
        #else
        96
        #endif
    }
    
    @ViewBuilder
    private func channelCardContent(for channel: JFChannel, index: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: channel.id)
                    .frame(width: iconOuterSize, height: iconOuterSize)
                    .blur(radius: iconBlurRadius)

                if #available(iOS 26.0, tvOS 26.0, *) {
                    RoundedRectangle(cornerRadius: iconCornerRadius, style: .continuous)
                        .glassEffect(.regular, in: .rect(cornerRadius: iconCornerRadius))
                } else {
                    RoundedRectangle(cornerRadius: iconCornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                }

                ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: channel.id)
                    .frame(width: iconInnerSize, height: iconInnerSize)
            }
            .frame(width: iconOuterSize, height: iconOuterSize)
            .clipShape(RoundedRectangle(cornerRadius: iconCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: iconCornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.25), radius: 8, x: 0, y: 4)
            
            if channel.isFavorite {
                Image(systemName: "heart.fill")
                    .foregroundColor(.red)
                    .font(favoriteBadgeFont)
                    .padding(favoriteBadgePadding)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
                    .padding(4)
            }
        }
        .accessibilityLabel(Text(channel.name))
    }

    private var iconOuterSize: CGFloat {
        #if os(tvOS)
        220
        #else
        84
        #endif
    }
    private var iconInnerSize: CGFloat {
        #if os(tvOS)
        176
        #else
        67
        #endif
    }
    private var iconCornerRadius: CGFloat {
        #if os(tvOS)
        16
        #else
        6
        #endif
    }
    private var iconBlurRadius: CGFloat {
        #if os(tvOS)
        32
        #else
        12
        #endif
    }
    private var favoriteBadgeFont: Font {
        #if os(tvOS)
        .title2
        #else
        .caption
        #endif
    }
    private var favoriteBadgePadding: CGFloat {
        #if os(tvOS)
        14
        #else
        6
        #endif
    }
}

// MARK: - Program Card

struct ProgramCard: View {
    let program: JFProgram
    let style: RowStyle
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vm: HomeViewModel

    private var now: Date { Date() }

    static func effectiveStyle(for program: JFProgram, requestedStyle: RowStyle) -> RowStyle {
        guard requestedStyle == .portrait, program.isLikelyMovie, program.primaryImageIsLandscape else {
            return requestedStyle
        }
        return .landscape
    }

    static func hasSubtitle(for program: JFProgram) -> Bool {
        if let ep = program.episodeTitle, !ep.isEmpty { return true }
        return program.parentIndexNumber != nil && program.indexNumber != nil
    }

    static func imageSize(for effectiveStyle: RowStyle) -> CGSize {
        #if os(tvOS)
        switch effectiveStyle {
        case .portrait: return CGSize(width: 220, height: 330)
        case .landscapeLarge: return CGSize(width: 560, height: 315)
        case .landscape: return CGSize(width: 380, height: 214)
        }
        #else
        switch effectiveStyle {
        case .portrait: return CGSize(width: 120, height: 180)
        case .landscapeLarge: return CGSize(width: 350, height: 197)
        case .landscape: return CGSize(width: 220, height: 124)
        }
        #endif
    }

    private var effectiveStyle: RowStyle {
        Self.effectiveStyle(for: program, requestedStyle: style)
    }

    private var isLive: Bool {
        guard let start = program.startDate else { return false }
        let end = program.endDate ?? start.addingTimeInterval(max(program.runTimeSeconds, 3600))
        return start <= now && end > now
    }

    var body: some View {
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL

        VStack(alignment: .leading, spacing: cardOuterSpacing) {
            ZStack(alignment: .bottomLeading) {
                Color.homeSecondaryBackground
                    .frame(width: imageWidth, height: imageHeight)

                if let url = URL(string: "\(base)/Items/\(program.id)/Images/Primary?maxWidth=500&ApiKey=\(appState.apiKey)") {
                    CachedAsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            ZStack {
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: imageWidth, height: imageHeight)
                                    .blur(radius: 26)
                                    .overlay(Rectangle().fill(.ultraThinMaterial))
                                    .clipped()

                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: imageWidth, height: imageHeight)
                            }
                        case .failure, .empty:
                            fallbackArtwork
                        @unknown default:
                            fallbackArtwork
                        }
                    }
                    .frame(width: imageWidth, height: imageHeight)
                } else {
                    fallbackArtwork
                }

                if let progress = progressRatio {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.black.opacity(0.45))
                            .frame(width: max(0, imageWidth - 16), height: 4)
                        Capsule()
                            .fill(isActuallyRecording ? Color.red : Color.white)
                            .frame(width: max(0, (imageWidth - 16) * progress), height: 4)
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 7)
                } else if isRecording {
                    Image(systemName: "record.circle")
                        .font(recordingIconFont)
                        .foregroundStyle(isActuallyRecording ? .red : .secondary)
                        .shadow(color: .black.opacity(0.5), radius: 3, x: 0, y: 1)
                        .padding(recordingIconPadding)
                }
            }
            .frame(width: imageWidth, height: imageHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(program.name)
                    .font(Self.headlineFont)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: imageWidth, alignment: .leading)

                if let subtitle = programSubtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Self.subheadlineFont)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .frame(width: imageWidth, alignment: .leading)
                }

                HStack(spacing: 5) {
                    if let cid = program.channelId, !cid.isEmpty {
                        ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                            .frame(width: Self.channelLogoSize, height: Self.channelLogoSize)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                    Text(scheduleFooterText)
                        .font(Self.footerFont)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(width: imageWidth, alignment: .leading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, Self.programCardBottomPadding)
    }

    private var cardOuterSpacing: CGFloat { Self.cardOuterSpacing }

    static var cardOuterSpacing: CGFloat {
        #if os(tvOS)
        10
        #else
        6
        #endif
    }

    static var programCardBottomPadding: CGFloat {
        #if os(tvOS)
        12
        #else
        2
        #endif
    }

    static var headlineFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .semibold)
        #else
        .subheadline.weight(.semibold)
        #endif
    }

    static var subheadlineFont: Font {
        #if os(tvOS)
        .system(size: 20)
        #else
        .caption
        #endif
    }

    static var footerFont: Font {
        #if os(tvOS)
        .system(size: 19)
        #else
        .caption2
        #endif
    }

    static var channelLogoSize: CGFloat {
        #if os(tvOS)
        24
        #else
        15
        #endif
    }

    private var imageWidth: CGFloat {
        Self.imageSize(for: effectiveStyle).width
    }

    private var imageHeight: CGFloat {
        Self.imageSize(for: effectiveStyle).height
    }

    private var fallbackAccentColor: Color {
        if program.isLikelyMovie || program.isMovie { return HomeCategory.movies.accentColor }
        if program.isKids { return HomeCategory.kids.accentColor }
        if program.isNews { return HomeCategory.news.accentColor }
        if HomeViewModel.isSportsContent(program) { return HomeCategory.sports.accentColor }
        return HomeCategory.shows.accentColor
    }

    private var fallbackIconName: String {
        if program.isLikelyMovie || program.isMovie { return "film" }
        if program.isKids { return "face.smiling" }
        if program.isNews { return "newspaper" }
        if HomeViewModel.isSportsContent(program) { return detectSportType(for: program).iconName }
        return "tv"
    }

    @ViewBuilder
    private var fallbackArtwork: some View {
        ZStack {
            LinearGradient(
                colors: [
                    fallbackAccentColor.opacity(0.24),
                    Color.homeSecondaryBackground
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: fallbackIconName)
                .font(.system(size: min(imageWidth, imageHeight) * 0.42, weight: .bold))
                .foregroundColor(fallbackAccentColor.opacity(0.16))
                .offset(x: imageWidth * 0.24, y: imageHeight * 0.08)

            if let cid = program.channelId, !cid.isEmpty {
                ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                    .frame(width: min(imageHeight * 0.46, 56), height: min(imageHeight * 0.46, 56))
            } else {
                Image(systemName: fallbackIconName)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: imageWidth, height: imageHeight)
    }

    private var programSubtitle: String? {
        let seasonEpisode: String? = {
            guard let s = program.parentIndexNumber, let e = program.indexNumber else { return nil }
            return String(format: "S%02dE%02d", s, e)
        }()
        if let ep = program.episodeTitle, !ep.isEmpty {
            if let se = seasonEpisode { return "\(se) • \(ep)" }
            return ep
        }
        return seasonEpisode
    }

    private var scheduleFooterText: String {
        let channel = program.channelName ?? vm.channelName(for: program.channelId) ?? "Live TV"
        guard let start = program.startDate else { return channel }
        if isLive, let end = program.endDate {
            return "\(channel) • Ends \(sportsScheduleTimeFormatter.string(from: end))"
        }
        let cal = Calendar.current
        let dayPrefix: String = {
            if cal.isDateInToday(start) { return "" }
            if cal.isDateInTomorrow(start) { return "Tomorrow, " }
            return "\(sportsScheduleShortDayFormatter.string(from: start)), "
        }()
        if let end = program.endDate, effectiveStyle != .portrait {
            return "\(channel) • \(dayPrefix)\(sportsScheduleTimeFormatter.string(from: start)) – \(sportsScheduleTimeFormatter.string(from: end))"
        }
        return "\(channel) • \(dayPrefix)\(sportsScheduleTimeFormatter.string(from: start))"
    }

    private var isRecording: Bool {
        return program.timerId != nil || program.seriesTimerId != nil
    }

    private var isSeriesNewOnly: Bool {
        guard let sid = program.seriesTimerId else { return false }
        return appState.seriesTimerRecordNewOnly[sid] ?? false
    }

    private var isSkippedBySeriesRule: Bool {
        guard program.timerId == nil, program.seriesTimerId != nil else { return false }
        return isSeriesNewOnly && !program.isNewEpisode
    }

    private var isActuallyRecording: Bool {
        guard isRecording else { return false }
        return !isSkippedBySeriesRule
    }

    private var recordingIconFont: Font {
        #if os(tvOS)
        .system(size: 26)
        #else
        .caption
        #endif
    }

    private var recordingIconPadding: CGFloat {
        #if os(tvOS)
        12
        #else
        8
        #endif
    }

    private var progressRatio: Double? {
        guard isLive, let start = program.startDate, let end = program.endDate else { return nil }
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return nil }
        let elapsed = now.timeIntervalSince(start)
        return min(max(elapsed / total, 0), 1)
    }
}

// MARK: - Horizontal Library Items Row

struct HorizontalLibraryItemsRow: View {
    let items: [JFItemDto]
    let style: RowStyle
    var playDirectly: Bool = false
    @EnvironmentObject private var appState: AppState
    #if os(tvOS)
    @EnvironmentObject private var coordinator: GlobalPlayerCoordinator
    #endif
    @State private var streamContext: HomeStreamContext? = nil

    private struct LibraryHeightSample: Identifiable {
        let id: String
        let title: String
        let hasSubtitle: Bool
        let hasSecondaryInfo: Bool
    }

    private var heightSamples: [LibraryHeightSample] {
        guard !items.isEmpty else { return [] }

        struct BucketKey: Hashable {
            let hasSubtitle: Bool
            let hasSecondaryInfo: Bool
        }

        var buckets: [BucketKey: [String]] = [:]
        for item in items {
            let hasSub = LibraryItemCard.hasSubtitle(for: item)
            let hasSec = LibraryItemCard.hasSecondaryInfo(for: item)
            buckets[BucketKey(hasSubtitle: hasSub, hasSecondaryInfo: hasSec), default: []].append(
                LibraryItemCard.displayTitle(for: item)
            )
        }

        let wrapThreshold: Double = {
            switch style {
            case .portrait: return 9.5
            case .landscape: return 16.5
            case .landscapeLarge: return 24.0
            }
        }()

        var samples: [LibraryHeightSample] = []
        for (key, titles) in buckets {
            let sorted = titles.sorted { estimatedGlyphWidth(of: $0) > estimatedGlyphWidth(of: $1) }
            let topTitles = Array(sorted.prefix(3))
            let maxScore = topTitles.first.map(estimatedGlyphWidth(of:)) ?? 0

            for (idx, t) in topTitles.enumerated() {
                samples.append(
                    LibraryHeightSample(
                        id: "\(key.hasSubtitle)_\(key.hasSecondaryInfo)_\(idx)",
                        title: t,
                        hasSubtitle: key.hasSubtitle,
                        hasSecondaryInfo: key.hasSecondaryInfo
                    )
                )
            }

            if maxScore >= wrapThreshold {
                samples.append(
                    LibraryHeightSample(
                        id: "\(key.hasSubtitle)_\(key.hasSecondaryInfo)_twoline",
                        title: "Ag\nAg",
                        hasSubtitle: key.hasSubtitle,
                        hasSecondaryInfo: key.hasSecondaryInfo
                    )
                )
            }
        }
        return samples
    }

    @ViewBuilder
    private var rowHeightReference: some View {
        let size = LibraryItemCard.imageSize(for: style)
        ZStack(alignment: .topLeading) {
            ForEach(heightSamples) { sample in
                VStack(alignment: .leading, spacing: LibraryItemCard.outerSpacing) {
                    Color.clear
                        .frame(width: size.width, height: size.height)

                    VStack(alignment: .leading, spacing: LibraryItemCard.textSpacing) {
                        Text(sample.title)
                            .font(LibraryItemCard.titleFont)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: size.width, alignment: .leading)

                        if sample.hasSubtitle {
                            Text("S01E01 • Episode")
                                .font(LibraryItemCard.subtitleFont)
                                .lineLimit(1)
                                .frame(width: size.width, alignment: .leading)
                        }

                        if sample.hasSecondaryInfo {
                            Text("2026")
                                .font(LibraryItemCard.captionFont)
                                .lineLimit(1)
                                .frame(width: size.width, alignment: .leading)
                        }
                    }
                }
                .padding(.bottom, LibraryItemCard.cardBottomPadding)
            }
        }
        .padding(.top, rowTopPadding)
        .padding(.bottom, rowBottomPadding)
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            ZStack(alignment: .topLeading) {
                rowHeightReference
                    .fixedSize(horizontal: true, vertical: true)
                    .frame(width: 1, alignment: .topLeading)
                    .clipped()
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                LazyHStack(alignment: .top, spacing: libraryRowSpacing) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        if playDirectly {
                            Button {
                                #if os(tvOS)
                                coordinator.closePlayback(appState: appState)
                                #endif
                                streamContext = HomeStreamContext(playlist: [item], startIndex: 0)
                            } label: {
                                LibraryItemCard(item: item, style: style)
                                    .environmentObject(appState)
                            }
                            #if os(tvOS)
                            .buttonStyle(TVPlainCardButtonStyle())
                            #else
                            .buttonStyle(.plain)
                            #endif
                        } else {
                            #if os(tvOS)
                            NavigationLink(destination: TVMediaItemDetailView(item: item).environmentObject(appState)) {
                                LibraryItemCard(item: item, style: style)
                                    .environmentObject(appState)
                            }
                            .buttonStyle(TVPlainCardButtonStyle())
                            #else
                            NavigationLink(destination: MediaItemDetailView(item: item).environmentObject(appState)) {
                                LibraryItemCard(item: item, style: style)
                                    .environmentObject(appState)
                            }
                            .buttonStyle(.plain)
                            #endif
                        }
                    }
                }
                .padding(.horizontal, rowHorizontalPadding)
                .padding(.top, rowTopPadding)
                .padding(.bottom, rowBottomPadding)
            }
        }
        .padding(.vertical, rowScrollNegativePadding)
        .fullScreenCover(item: $streamContext) { context in
            #if os(tvOS)
            TVPlanktonPlayerView(playlist: context.playlist, startIndex: context.startIndex)
                .environmentObject(appState)
            #else
            PlanktonPlayerView(
                playlist: context.playlist,
                startIndex: context.startIndex,
                seriesName: nil,
                appState: appState
            )
            .environmentObject(appState)
            #endif
        }
    }

    private var rowHorizontalPadding: CGFloat {
        #if os(tvOS)
        60
        #else
        16
        #endif
    }

    private var libraryRowSpacing: CGFloat {
        #if os(tvOS)
        70
        #else
        12
        #endif
    }
    
    private var rowTopPadding: CGFloat {
        #if os(tvOS)
        40
        #else
        4
        #endif
    }

    private var rowBottomPadding: CGFloat {
        #if os(tvOS)
        40
        #else
        8
        #endif
    }

    private var rowScrollNegativePadding: CGFloat {
        #if os(tvOS)
        -40
        #else
        0
        #endif
    }
}

// MARK: - Library Item Card

struct LibraryItemCard: View {
    let item: JFItemDto
    let style: RowStyle
    @EnvironmentObject private var appState: AppState

    @ViewBuilder
    private func renderImage(image: Image) -> some View {
        image
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: imageWidth, height: imageHeight)
            .clipped()
    }

    var body: some View {
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL
        
        VStack(alignment: .leading, spacing: outerSpacing) {
            ZStack(alignment: .bottomLeading) {
                Color.homeSecondaryBackground
                    .frame(width: imageWidth, height: imageHeight)

                let primaryTag = item.effectivePrimaryImageTag
                let backdropTag = item.effectiveBackdropImageTag
                let tag = (style == .portrait) ? primaryTag : (backdropTag ?? primaryTag)
                let imageType = (style == .portrait) ? "Primary" : (backdropTag != nil ? "Backdrop/0" : "Primary")
                let imageItemId = item.effectiveImageItemId

                if let tag = tag,
                   let url = URL(string: "\(base)/Items/\(imageItemId)/Images/\(imageType)?tag=\(tag)&maxWidth=\(fetchMaxWidth)") {
                    CachedAsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            renderImage(image: image)
                        case .failure, .empty:
                            fallbackImage
                        @unknown default:
                            fallbackImage
                        }
                    }
                } else {
                    fallbackImage
                }

                if let progress = progressRatio, progress > 0, progress < 1 {
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.black.opacity(0.35))
                            .frame(width: max(0, imageWidth - 12), height: 4)
                        Rectangle()
                            .fill(Color.blue)
                            .frame(width: max(0, (imageWidth - 12) * progress), height: 4)
                    }
                    .clipShape(Capsule())
                    .padding(6)
                }
            }
            .frame(width: imageWidth, height: imageHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)
            
            VStack(alignment: .leading, spacing: Self.textSpacing) {
                Text(displayTitle)
                    .font(Self.titleFont)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: imageWidth, alignment: .leading)
                
                if let subtitle = itemSubtitle {
                    Text(subtitle)
                        .font(Self.subtitleFont)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .frame(width: imageWidth, alignment: .leading)
                }
                
                if let secondaryInfo = secondaryInfoLine {
                    Text(secondaryInfo)
                        .font(Self.captionFont)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .frame(width: imageWidth, alignment: .leading)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, Self.cardBottomPadding)
    }

    static var cardBottomPadding: CGFloat {
        #if os(tvOS)
        24
        #else
        2
        #endif
    }

    private var fetchMaxWidth: Int {
        #if os(tvOS)
        switch style {
        case .portrait: return 500
        case .landscapeLarge: return 700
        case .landscape: return 700
        }
        #else
        style == .portrait ? 300 : 400
        #endif
    }

    static func imageSize(for style: RowStyle) -> CGSize {
        #if os(tvOS)
        switch style {
        case .portrait: return CGSize(width: 220, height: 330)
        case .landscapeLarge: return CGSize(width: 480, height: 270)
        case .landscape: return CGSize(width: 460, height: 259)
        }
        #else
        switch style {
        case .portrait: return CGSize(width: 120, height: 180)
        case .landscapeLarge: return CGSize(width: 300, height: 169)
        case .landscape: return CGSize(width: 220, height: 124)
        }
        #endif
    }

    private var imageWidth: CGFloat { Self.imageSize(for: style).width }
    private var imageHeight: CGFloat { Self.imageSize(for: style).height }

    private var outerSpacing: CGFloat { Self.outerSpacing }

    static var outerSpacing: CGFloat {
        #if os(tvOS)
        14
        #else
        6
        #endif
    }

    static var textSpacing: CGFloat {
        #if os(tvOS)
        6
        #else
        2
        #endif
    }
    static var titleFont: Font {
        #if os(tvOS)
        .system(size: 26, weight: .semibold)
        #else
        .headline
        #endif
    }
    static var subtitleFont: Font {
        #if os(tvOS)
        .system(size: 22)
        #else
        .subheadline
        #endif
    }
    static var captionFont: Font {
        #if os(tvOS)
        .system(size: 20)
        #else
        .caption
        #endif
    }

    static func displayTitle(for item: JFItemDto) -> String {
        if item.Type.lowercased() == "episode", let seriesName = item.SeriesName, !seriesName.isEmpty {
            return seriesName
        }
        return item.Name
    }

    static func hasSubtitle(for item: JFItemDto) -> Bool {
        if item.Type.lowercased() == "episode" {
            let hasSE = item.ParentIndexNumber != nil || item.IndexNumber != nil
            return hasSE || !item.Name.isEmpty
        }
        return (item.Genres?.first?.isEmpty == false)
    }

    static func hasSecondaryInfo(for item: JFItemDto) -> Bool {
        item.ProductionYear != nil
    }

    private var displayTitle: String {
        Self.displayTitle(for: item)
    }

    private var itemSubtitle: String? {
        if item.Type.lowercased() == "episode" {
            let s = item.ParentIndexNumber.map { String(format: "S%02d", $0) } ?? ""
            let e = item.IndexNumber.map { String(format: "E%02d", $0) } ?? ""
            let se = [s, e].filter { !$0.isEmpty }.joined()
            
            if !se.isEmpty {
                return "\(se) • \(item.Name)"
            } else {
                return item.Name
            }
        }
        return item.Genres?.first
    }

    @ViewBuilder
    private var fallbackImage: some View {
        VStack(spacing: 8) {
            Image(systemName: item.Type == "Series" ? "tv" : "film")
                .font(.system(size: fallbackIconSize))
                .foregroundColor(.secondary)
            Text(item.Name)
                .font(.system(size: fallbackTextSize, weight: .medium))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 6)
        }
        .frame(width: imageWidth, height: imageHeight)
        .background(Color.homeSecondaryBackground)
    }

    private var fallbackIconSize: CGFloat {
        #if os(tvOS)
        style == .portrait ? 48 : 40
        #else
        style == .portrait ? 28 : 24
        #endif
    }
    private var fallbackTextSize: CGFloat {
        #if os(tvOS)
        22
        #else
        10
        #endif
    }

    private var secondaryInfoLine: String? {
        if let year = item.ProductionYear {
            return String(year)
        }
        return nil
    }

    private var progressRatio: Double? {
        guard let ticks = item.UserData?.PlaybackPositionTicks, ticks > 0,
              let total = item.RunTimeTicks, total > 0 else { return nil }
        return min(max(Double(ticks) / Double(total), 0.0), 1.0)
    }
}

// MARK: - Shared Sport Classification & Schedule Grid Components

enum SportType: String, CaseIterable, Identifiable {
    case all = "All Sports"
    case football = "Football"
    case basketball = "Basketball"
    case baseball = "Baseball"
    case hockey = "Hockey"
    case soccer = "Soccer"
    case motorsports = "Motorsports"
    case golf = "Golf"
    case tennis = "Tennis"
    case combat = "Combat Sports"
    case other = "Other Sports"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .all: return "sportscourt.fill"
        case .football: return "football.fill"
        case .basketball: return "basketball.fill"
        case .baseball: return "baseball.fill"
        case .hockey: return "hockey.puck.fill"
        case .soccer: return "soccerball"
        case .motorsports: return "flag.pattern.checkered"
        case .golf: return "figure.golf"
        case .tennis: return "tennisball.fill"
        case .combat: return "figure.boxing"
        case .other: return "trophy.fill"
        }
    }

    var shortBadgeLabel: String {
        switch self {
        case .all: return "Sports"
        case .football: return "Football"
        case .basketball: return "Basketball"
        case .baseball: return "Baseball"
        case .hockey: return "Hockey"
        case .soccer: return "Soccer"
        case .motorsports: return "Racing"
        case .golf: return "Golf"
        case .tennis: return "Tennis"
        case .combat: return "Combat"
        case .other: return "Sports"
        }
    }
}

func detectSportType(for program: JFProgram) -> SportType {
    if let genres = program.genres {
        for genre in genres {
            let g = genre.lowercased()
            if g.contains("football") { return .football }
            if g.contains("basketball") { return .basketball }
            if g.contains("baseball") || g.contains("softball") { return .baseball }
            if g.contains("hockey") { return .hockey }
            if g.contains("soccer") || g.contains("futbol") { return .soccer }
            if g.contains("racing") || g.contains("auto") || g.contains("motor") { return .motorsports }
            if g.contains("golf") { return .golf }
            if g.contains("tennis") { return .tennis }
            if g.contains("boxing") || g.contains("mma") || g.contains("wrestling") || g.contains("martial") { return .combat }
        }
    }

    let rawTitle = program.name
    let rawSubtitle = program.episodeTitle ?? ""
    let rawSeries = program.seriesName ?? ""
    let rawChannel = program.channelName ?? ""
    let combined = "\(rawTitle) \(rawSubtitle) \(rawSeries) \(rawChannel)".lowercased()

    if let league = SportsMatchEngine.shared.detectLeague(from: combined) {
        switch league {
        case .ncaaf, .nfl:
            return .football
        case .nba, .ncaam:
            return .basketball
        case .mlb:
            return .baseball
        case .nhl:
            return .hockey
        case .mls, .epl:
            return .soccer
        }
    }

    if combined.contains("football") || combined.contains("nfl") || combined.contains("ncaaf") ||
       combined.contains("cfb") || combined.contains("super bowl") || combined.contains("cfl") ||
       (combined.contains("bowl") && !combined.contains("bowling")) {
        return .football
    }
    if combined.contains("basketball") || combined.contains("nba") || combined.contains("ncaam") ||
       combined.contains("cbb") || combined.contains("wnba") || combined.contains("march madness") {
        return .basketball
    }
    if combined.contains("baseball") || combined.contains("mlb") || combined.contains("world series") ||
       combined.contains("softball") {
        return .baseball
    }
    if combined.contains("hockey") || combined.contains("nhl") || combined.contains("stanley cup") {
        return .hockey
    }
    if combined.contains("soccer") || combined.contains("futbol") || combined.contains("premier league") ||
       combined.contains("epl") || combined.contains("mls") || combined.contains("uefa") ||
       combined.contains("champions league") || combined.contains("la liga") || combined.contains("serie a") ||
       combined.contains("bundesliga") || combined.contains("fifa") {
        return .soccer
    }
    if combined.contains("nascar") || combined.contains("formula 1") || combined.contains("f1") ||
       combined.contains("indycar") || combined.contains("motogp") || combined.contains("drag racing") ||
       combined.contains("motorsport") {
        return .motorsports
    }
    if combined.contains("golf") || combined.contains("pga") || combined.contains("lpga") ||
       combined.contains("liv golf") || combined.contains("ryder cup") || combined.contains("masters") {
        return .golf
    }
    if combined.contains("tennis") || combined.contains("atp") || combined.contains("wta") ||
       combined.contains("wimbledon") || combined.contains("us open") {
        return .tennis
    }
    if combined.contains("ufc") || combined.contains("mma") || combined.contains("boxing") ||
       combined.contains("wwe") || combined.contains("fight night") || combined.contains("wrestling") {
        return .combat
    }

    return .other
}

struct SportsScheduleSection: Identifiable {
    let id: String
    let title: String
    let pillTitle: String
    let subtitle: String?
    let isLiveSection: Bool
    let programs: [JFProgram]
}

private let sportsScheduleWeekdayDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEEE, MMM d"
    return f
}()

private let sportsScheduleShortDayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEE, MMM d"
    return f
}()

private let sportsScheduleTimeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "h:mm a"
    return f
}()

/// Filters sports programs to show games/events and sports talk shows, hiding other sports-related shows.
func availableScheduledSportsGames(from programs: [JFProgram]) -> [JFProgram] {
    programs.filter { HomeViewModel.isEligibleForSportsSection($0, resolvedChannelName: $0.channelName) }
}

/// Groups available sports games chronologically into `Live Now` and per-day schedule sections.
func buildSportsScheduleSections(from programs: [JFProgram], now: Date = Date()) -> [SportsScheduleSection] {
    let cal = Calendar.current
    var liveGames: [JFProgram] = []
    var upcomingByDay: [Date: [JFProgram]] = [:]
    var unscheduled: [JFProgram] = []

    for program in programs {
        if let start = program.startDate {
            let inferredEnd: Date = {
                if let end = program.endDate { return end }
                if program.runTimeSeconds > 0 { return start.addingTimeInterval(program.runTimeSeconds) }
                return start.addingTimeInterval(2 * 3600)
            }()
            if inferredEnd <= now { continue }
            if start <= now && inferredEnd > now {
                liveGames.append(program)
            } else {
                let dayStart = cal.startOfDay(for: start)
                upcomingByDay[dayStart, default: []].append(program)
            }
        } else {
            unscheduled.append(program)
        }
    }

    func sortChronologically(_ list: [JFProgram]) -> [JFProgram] {
        list.sorted { a, b in
            let sa = a.startDate ?? .distantFuture
            let sb = b.startDate ?? .distantFuture
            if sa == sb {
                return (a.channelName ?? "").localizedCaseInsensitiveCompare(b.channelName ?? "") == .orderedAscending
            }
            return sa < sb
        }
    }

    var sections: [SportsScheduleSection] = []

    if !liveGames.isEmpty {
        sections.append(
            SportsScheduleSection(
                id: "live_now",
                title: "Live Now",
                pillTitle: "Live Now",
                subtitle: "\(liveGames.count) \(liveGames.count == 1 ? "game" : "games") airing",
                isLiveSection: true,
                programs: sortChronologically(liveGames)
            )
        )
    }

    let sortedDays = upcomingByDay.keys.sorted()
    for day in sortedDays {
        guard let dayPrograms = upcomingByDay[day], !dayPrograms.isEmpty else { continue }
        let sortedList = sortChronologically(dayPrograms)
        let title: String
        let pillTitle: String
        let subtitle: String?

        if cal.isDateInToday(day) {
            title = liveGames.isEmpty ? "Today's Schedule" : "Later Today"
            pillTitle = "Today"
            subtitle = sportsScheduleShortDayFormatter.string(from: day)
        } else if cal.isDateInTomorrow(day) {
            title = "Tomorrow"
            pillTitle = "Tomorrow"
            subtitle = sportsScheduleShortDayFormatter.string(from: day)
        } else {
            title = sportsScheduleWeekdayDateFormatter.string(from: day)
            pillTitle = sportsScheduleShortDayFormatter.string(from: day)
            subtitle = nil
        }

        sections.append(
            SportsScheduleSection(
                id: "day_\(Int(day.timeIntervalSince1970))",
                title: title,
                pillTitle: pillTitle,
                subtitle: subtitle,
                isLiveSection: false,
                programs: sortedList
            )
        )
    }

    if !unscheduled.isEmpty {
        sections.append(
            SportsScheduleSection(
                id: "scheduled_other",
                title: "Available Games",
                pillTitle: "Other",
                subtitle: nil,
                isLiveSection: false,
                programs: unscheduled
            )
        )
    }

    return sections
}

struct SportsGameGridCard: View {
    let program: JFProgram
    var includeDayInBadge: Bool = false
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vm: HomeViewModel

    private var now: Date { Date() }

    private var isLive: Bool {
        guard let start = program.startDate else { return false }
        let end = program.endDate ?? start.addingTimeInterval(max(program.runTimeSeconds, 7200))
        return start <= now && end > now
    }

    private var sportType: SportType {
        detectSportType(for: program)
    }

    private static let genericLeagueTitles: Set<String> = [
        "nfl football", "nba basketball", "mlb baseball", "nhl hockey",
        "college football", "men's college basketball", "women's college basketball",
        "college basketball", "college baseball", "college softball",
        "mls soccer", "premier league soccer", "soccer", "football",
        "basketball", "baseball", "hockey", "golf", "tennis", "boxing"
    ]

    private var displayHeadline: String {
        if let ep = program.episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !ep.isEmpty {
            let epLower = ep.lowercased()
            let titleLower = program.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isMatchupSubtitle = epLower.contains(" vs ") || epLower.contains(" vs. ") || epLower.contains(" at ") || epLower.contains(" @ ")
            if isMatchupSubtitle || Self.genericLeagueTitles.contains(titleLower) {
                return ep
            }
        }
        return program.name
    }

    private var displaySubheadline: String? {
        guard let ep = program.episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !ep.isEmpty else {
            return nil
        }
        if displayHeadline == ep {
            return program.name
        }
        return ep
    }

    private var scheduleFooterText: String {
        let channel = program.channelName ?? vm.channelName(for: program.channelId) ?? "Live TV"
        guard let start = program.startDate else { return channel }
        if isLive, let end = program.endDate {
            return "\(channel) • Ends \(sportsScheduleTimeFormatter.string(from: end))"
        }
        let cal = Calendar.current
        let dayPrefix: String = {
            if !includeDayInBadge || cal.isDateInToday(start) { return "" }
            if cal.isDateInTomorrow(start) { return "Tomorrow, " }
            return "\(sportsScheduleShortDayFormatter.string(from: start)), "
        }()
        if let end = program.endDate {
            return "\(channel) • \(dayPrefix)\(sportsScheduleTimeFormatter.string(from: start)) – \(sportsScheduleTimeFormatter.string(from: end))"
        }
        return "\(channel) • \(dayPrefix)\(sportsScheduleTimeFormatter.string(from: start))"
    }

    private var isRecording: Bool {
        program.timerId != nil || program.seriesTimerId != nil
    }

    private var isSeriesNewOnly: Bool {
        guard let sid = program.seriesTimerId else { return false }
        return appState.seriesTimerRecordNewOnly[sid] ?? false
    }

    private var isSkippedBySeriesRule: Bool {
        guard program.timerId == nil, program.seriesTimerId != nil else { return false }
        return isSeriesNewOnly && !program.isNewEpisode
    }

    private var isActuallyRecording: Bool {
        guard isRecording else { return false }
        return !isSkippedBySeriesRule
    }

    private var progressRatio: Double? {
        guard isLive, let start = program.startDate, let end = program.endDate else { return nil }
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return nil }
        return min(max(now.timeIntervalSince(start) / total, 0), 1)
    }

    var body: some View {
        let base = appState.serverURL.hasSuffix("/") ? String(appState.serverURL.dropLast()) : appState.serverURL

        VStack(alignment: .leading, spacing: cardOuterSpacing) {
            Color.homeSecondaryBackground
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay {
                    GeometryReader { geo in
                        ZStack(alignment: .bottomLeading) {
                            if let url = URL(string: "\(base)/Items/\(program.id)/Images/Primary?maxWidth=500&ApiKey=\(appState.apiKey)") {
                                CachedAsyncImage(url: url) { phase in
                                    switch phase {
                                    case .success(let image):
                                        ZStack {
                                            image
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: geo.size.width, height: geo.size.height)
                                                .blur(radius: 26)
                                                .overlay(Rectangle().fill(.ultraThinMaterial))
                                                .clipped()

                                            image
                                                .resizable()
                                                .aspectRatio(contentMode: .fit)
                                                .frame(width: geo.size.width, height: geo.size.height)
                                        }
                                    case .failure, .empty:
                                        fallbackArtwork(size: geo.size)
                                    @unknown default:
                                        fallbackArtwork(size: geo.size)
                                    }
                                }
                            } else {
                                fallbackArtwork(size: geo.size)
                            }

                            if let progress = progressRatio {
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.black.opacity(0.45))
                                        .frame(width: max(0, geo.size.width - 16), height: 4)
                                    Capsule()
                                        .fill(isActuallyRecording ? Color.red : Color.white)
                                        .frame(width: max(0, (geo.size.width - 16) * progress), height: 4)
                                }
                                .padding(.horizontal, 8)
                                .padding(.bottom, 7)
                            } else if isRecording {
                                Image(systemName: "record.circle")
                                    .font(recordingIconFont)
                                    .foregroundStyle(isActuallyRecording ? .red : .secondary)
                                    .shadow(color: .black.opacity(0.5), radius: 3, x: 0, y: 1)
                                    .padding(recordingIconPadding)
                            }
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(displayHeadline)
                    .font(headlineFont)
                    .foregroundColor(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let sub = displaySubheadline, !sub.isEmpty {
                    Text(sub)
                        .font(subheadlineFont)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 5) {
                    if let cid = program.channelId, !cid.isEmpty {
                        ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                            .frame(width: channelLogoSize, height: channelLogoSize)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    }
                    Text(scheduleFooterText)
                        .font(footerFont)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func fallbackArtwork(size: CGSize) -> some View {
        ZStack {
            LinearGradient(
                colors: [
                    HomeCategory.sports.accentColor.opacity(0.24),
                    Color.homeSecondaryBackground
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: sportType.iconName)
                .font(.system(size: min(size.width, size.height) * 0.42, weight: .bold))
                .foregroundColor(HomeCategory.sports.accentColor.opacity(0.16))
                .offset(x: size.width * 0.24, y: size.height * 0.08)

            if let cid = program.channelId, !cid.isEmpty {
                ChannelImageView(baseUrl: appState.serverURL, apiKey: appState.apiKey, channelId: cid)
                    .frame(width: min(size.height * 0.46, 56), height: min(size.height * 0.46, 56))
            } else {
                Image(systemName: sportType.iconName)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var cardOuterSpacing: CGFloat {
        #if os(tvOS)
        10
        #else
        6
        #endif
    }

    private var recordingIconFont: Font {
        #if os(tvOS)
        .system(size: 26)
        #else
        .caption
        #endif
    }

    private var recordingIconPadding: CGFloat {
        #if os(tvOS)
        12
        #else
        8
        #endif
    }

    private var headlineFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .semibold)
        #else
        .subheadline.weight(.semibold)
        #endif
    }

    private var subheadlineFont: Font {
        #if os(tvOS)
        .system(size: 20)
        #else
        .caption
        #endif
    }

    private var footerFont: Font {
        #if os(tvOS)
        .system(size: 19)
        #else
        .caption2
        #endif
    }

    private var channelLogoSize: CGFloat {
        #if os(tvOS)
        24
        #else
        15
        #endif
    }
}

struct SportsGamesGrid: View {
    let programs: [JFProgram]
    var includeDayInBadge: Bool = false
    var horizontalPadding: CGFloat? = nil

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var vm: HomeViewModel
    #if !os(tvOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var columns: [GridItem] {
        #if os(tvOS)
        return [GridItem(.adaptive(minimum: 380, maximum: 540), spacing: 36, alignment: .top)]
        #else
        let minWidth: CGFloat = (horizontalSizeClass == .regular) ? 230 : 152
        return [GridItem(.adaptive(minimum: minWidth, maximum: 340), spacing: 14, alignment: .top)]
        #endif
    }

    private var rowSpacing: CGFloat {
        #if os(tvOS)
        36
        #else
        18
        #endif
    }

    private var effectiveHorizontalPadding: CGFloat {
        if let horizontalPadding { return horizontalPadding }
        #if os(tvOS)
        return 60
        #else
        return 16
        #endif
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: rowSpacing) {
            ForEach(programs) { program in
                #if os(tvOS)
                NavigationLink(destination: TVProgramView(program: program, appState: appState)
                    .environmentObject(appState)
                    .environmentObject(vm)) {
                    SportsGameGridCard(program: program, includeDayInBadge: includeDayInBadge)
                        .environmentObject(appState)
                        .environmentObject(vm)
                }
                .buttonStyle(TVPlainCardButtonStyle())
                #else
                NavigationLink(destination: ProgramView(program: program, appState: appState)
                    .environmentObject(appState)
                    .environmentObject(vm)) {
                    SportsGameGridCard(program: program, includeDayInBadge: includeDayInBadge)
                        .environmentObject(appState)
                        .environmentObject(vm)
                }
                .buttonStyle(.plain)
                #endif
            }
        }
        .padding(.horizontal, effectiveHorizontalPadding)
    }
}
