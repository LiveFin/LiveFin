//
//  HomeView.swift
//  LiveFin
//
//  Created by KPGamingz on 9/12/25.
//

import SwiftUI
import Combine

// MARK: - Category Pills Bar

struct CategoryPillsBar: View {
    @Binding var selectedCategory: HomeCategory
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HomeCategory.allCases) { category in
                    let isSelected = selectedCategory == category
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            selectedCategory = category
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: category.iconName)
                                .font(.subheadline.weight(.medium))
                            Text(category.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        }
                        .foregroundColor(isSelected ? .white : .primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Group {
                                if isSelected {
                                    Capsule().fill(category.pillGradient)
                                } else {
                                    Capsule().fill(Color.homeSecondaryBackground)
                                }
                            }
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.08), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Category Section Container (Home Feed)

struct CategorySectionContainer<Content: View>: View {
    let category: HomeCategory
    let onSeeAll: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(action: onSeeAll) {
                    HStack(spacing: 8) {
                        Image(systemName: category.iconName)
                            .font(.title3.weight(.bold))
                            .foregroundColor(category.accentColor)
                        Text(category.rawValue)
                            .font(.title2.bold())
                            .foregroundColor(.primary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: onSeeAll) {
                    HStack(spacing: 4) {
                        Text("See All")
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                    }
                    .foregroundColor(category.accentColor)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal)
            .padding(.top, 4)

            content()
        }
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(category.sectionGradient(for: colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(category.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.1), lineWidth: 1)
                )
                .padding(.horizontal, 8)
        )
    }
}

// MARK: - Sub Filter Pills Bar

struct CategorySubFilterBar: View {
    let items: [String]
    @Binding var selectedItem: String
    let accentColor: Color

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    let isSelected = selectedItem == item
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedItem = item
                        }
                    } label: {
                        Text(item)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                            .foregroundColor(isSelected ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(isSelected ? accentColor : Color.platformTertiaryFill)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 2)
        }
    }
}

// MARK: - Category Detail Content View

struct CategoryDetailContentView: View {
    let category: HomeCategory
    let programs: [JFProgram]
    let rowStyle: RowStyle
    let emptyMessage: String

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel
    @Environment(\.colorScheme) private var colorScheme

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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                let hasLibraryContent = !relatedSeriesWatching.isEmpty || !relatedSeriesUpNext.isEmpty || !relatedMoviesWatching.isEmpty || !relatedRecentMovies.isEmpty
                let isCategoryEmpty = programs.isEmpty && !hasLibraryContent

                if isCategoryEmpty {
                    emptyCategoryState
                } else {
                    // Airing Now Section
                    if !onNowPrograms.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("Airing Now")
                            HorizontalProgramsRow(
                                programs: onNowPrograms,
                                style: rowStyle == .portrait ? .portrait : .landscapeLarge
                            )
                            .environmentObject(appState)
                            .environmentObject(vm)
                        }
                    }

                    // Shows Library Sections
                    if !relatedSeriesWatching.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("Continue Watching Series")
                            HorizontalLibraryItemsRow(
                                items: relatedSeriesWatching,
                                style: .landscape,
                                playDirectly: true
                            )
                            .environmentObject(appState)
                        }
                    }

                    if !relatedSeriesUpNext.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("Up Next")
                            HorizontalLibraryItemsRow(
                                items: relatedSeriesUpNext,
                                style: .landscape,
                                playDirectly: true
                            )
                            .environmentObject(appState)
                        }
                    }

                    // Movies Library Sections
                    if !relatedMoviesWatching.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("Continue Watching Movies")
                            HorizontalLibraryItemsRow(
                                items: relatedMoviesWatching,
                                style: .landscape,
                                playDirectly: true
                            )
                            .environmentObject(appState)
                        }
                    }

                    if !relatedRecentMovies.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("Recently Added Movies")
                            HorizontalLibraryItemsRow(
                                items: relatedRecentMovies,
                                style: .portrait,
                                playDirectly: false
                            )
                            .environmentObject(appState)
                        }
                    }

                    // Upcoming Programs Section
                    if !upcomingPrograms.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("Upcoming \(category.rawValue)")
                            HorizontalProgramsRow(programs: upcomingPrograms, style: rowStyle)
                                .environmentObject(appState)
                                .environmentObject(vm)
                        }
                    }

                    // If neither onNow nor upcoming split cleanly, display all
                    if onNowPrograms.isEmpty && upcomingPrograms.isEmpty && !programs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("All \(category.rawValue)")
                            HorizontalProgramsRow(programs: programs, style: rowStyle)
                                .environmentObject(appState)
                                .environmentObject(vm)
                        }
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .refreshable {
            await vm.refresh(appState: appState, force: true)
        }
    }

    private var emptyCategoryState: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 50)
            Image(systemName: category.iconName)
                .font(.system(size: 54))
                .foregroundColor(category.accentColor.opacity(0.8))
            Text("No \(category.rawValue) Currently Available")
                .font(.title3.bold())
                .foregroundColor(.primary)
            Text(emptyMessage)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                Task { await vm.refresh(appState: appState, force: true) }
            } label: {
                Label("Refresh Guide", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .tint(category.accentColor)
            .padding(.top, 8)
            Spacer(minLength: 60)
        }
    }
}

// MARK: - Individual Category Views

// MARK: - Show Classification Engine

enum ShowCategory: String, CaseIterable, Identifiable {
    case all = "All Shows"
    case drama = "Drama"
    case comedy = "Comedy"
    case crime = "Crime & Mystery"
    case action = "Action & Adventure"
    case animation = "Animation"
    case reality = "Reality & Game Shows"
    case scifi = "Sci-Fi & Fantasy"
    case documentary = "Documentaries"
    case talk = "Talk Shows"
    case family = "Family & Kids"
    case other = "Other Shows"

    var id: String { rawValue }
}

func detectShowCategory(for program: JFProgram) -> ShowCategory {
    let genres = (program.genres ?? []).map { $0.lowercased() }
    let combined = "\(program.name) \(program.seriesName ?? "") \(program.episodeTitle ?? "") \(program.overview ?? "")".lowercased()

    for g in genres {
        if g.contains("animation") || g.contains("anime") || g.contains("cartoon") { return .animation }
        if g.contains("comedy") || g.contains("sitcom") || g.contains("parody") { return .comedy }
        if g.contains("crime") || g.contains("mystery") || g.contains("detective") || g.contains("police") || g.contains("investigation") { return .crime }
        if g.contains("science fiction") || g.contains("sci-fi") || g.contains("fantasy") || g.contains("supernatural") { return .scifi }
        if g.contains("action") || g.contains("adventure") || g.contains("western") { return .action }
        if g.contains("drama") || g.contains("soap") || g.contains("telenovela") { return .drama }
        if g.contains("reality") || g.contains("game show") || g.contains("competition") || g.contains("lifestyle") { return .reality }
        if g.contains("talk") || g.contains("variety") || g.contains("entertainment") || g.contains("interview") { return .talk }
        if g.contains("documentary") || g.contains("docuseries") || g.contains("history") || g.contains("biography") { return .documentary }
        if g.contains("children") || g.contains("family") || g.contains("kids") { return .family }
    }

    if combined.contains("animated") || combined.contains("anime") || combined.contains("cartoon") { return .animation }
    if combined.contains("talk show") || combined.contains("late night") || combined.contains("tonight show") || combined.contains("daily show") { return .talk }
    if combined.contains("docuseries") || combined.contains("documentary") { return .documentary }
    if combined.contains("sitcom") || combined.contains("comedy") { return .comedy }
    if combined.contains("crime") || combined.contains("murder") || combined.contains("fbi") || combined.contains("detective") || combined.contains("sheriff") || combined.contains("police") || combined.contains("csi") || combined.contains("ncis") || combined.contains("law & order") { return .crime }
    if combined.contains("sci-fi") || combined.contains("space") || combined.contains("alien") || combined.contains("star trek") || combined.contains("supernatural") || combined.contains("fantasy") { return .scifi }
    if combined.contains("action") || combined.contains("adventure") { return .action }
    if combined.contains("reality") || combined.contains("survivor") || combined.contains("bachelor") || combined.contains("idol") || combined.contains("voice") || combined.contains("game show") || combined.contains("wheel of fortune") || combined.contains("jeopardy") { return .reality }
    if combined.contains("drama") { return .drama }

    return .other
}

// MARK: - Shows Category View (Sorted by Individual Categories)

struct ShowsCategoryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedCategory: String = "All Shows"

    private var onNowPrograms: [JFProgram] {
        let now = Date()
        return vm.shows.filter { p in
            guard let start = p.startDate, let end = p.endDate else { return false }
            return start <= now && end > now
        }
    }

    private var relatedSeriesWatching: [JFItemDto] {
        vm.continueWatching.filter { item in
            let type = item.Type.lowercased()
            return type == "series" || type == "episode"
        }
    }

    private var relatedSeriesUpNext: [JFItemDto] {
        vm.upNext.filter { item in
            let type = item.Type.lowercased()
            return type == "series" || type == "episode"
        }
    }

    private var programsByCategory: [(category: ShowCategory, programs: [JFProgram])] {
        let checkOrder: [ShowCategory] = [.drama, .comedy, .crime, .action, .animation, .reality, .scifi, .documentary, .talk, .family, .other]
        var result: [(category: ShowCategory, programs: [JFProgram])] = []
        for cat in checkOrder {
            let matched = vm.shows.filter { detectShowCategory(for: $0) == cat }
            if !matched.isEmpty {
                result.append((category: cat, programs: matched))
            }
        }
        return result
    }

    private var availableCategoryTitles: [String] {
        var titles = ["All Shows"]
        titles.append(contentsOf: programsByCategory.map { "\($0.category.rawValue) (\($0.programs.count))" })
        return titles
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let hasLibraryContent = !relatedSeriesWatching.isEmpty || !relatedSeriesUpNext.isEmpty
                if vm.shows.isEmpty && !hasLibraryContent {
                    VStack(spacing: 16) {
                        Spacer(minLength: 60)
                        Image(systemName: HomeCategory.shows.iconName)
                            .font(.system(size: 54))
                            .foregroundColor(HomeCategory.shows.accentColor.opacity(0.8))
                        Text("No TV Shows Currently Available")
                            .font(.title3.bold())
                            .foregroundColor(.primary)
                        Text("No TV shows currently scheduled in your guide.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button {
                            Task { await vm.refresh(appState: appState, force: true) }
                        } label: {
                            Label("Refresh Guide", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .tint(HomeCategory.shows.accentColor)
                        .padding(.top, 8)
                        Spacer(minLength: 80)
                    }
                } else {
                    if programsByCategory.count > 1 {
                        CategorySubFilterBar(
                            items: availableCategoryTitles,
                            selectedItem: $selectedCategory,
                            accentColor: HomeCategory.shows.accentColor
                        )
                    }

                    let activeCatRaw = selectedCategory.components(separatedBy: " (").first ?? selectedCategory
                    let isAll = activeCatRaw == "All Shows"

                    if isAll {
                        if !onNowPrograms.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Airing Now")
                                HorizontalProgramsRow(programs: onNowPrograms, style: .landscapeLarge)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if !relatedSeriesWatching.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Continue Watching Series")
                                HorizontalLibraryItemsRow(
                                    items: relatedSeriesWatching,
                                    style: .landscape,
                                    playDirectly: true
                                )
                                .environmentObject(appState)
                            }
                        }

                        if !relatedSeriesUpNext.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Up Next")
                                HorizontalLibraryItemsRow(
                                    items: relatedSeriesUpNext,
                                    style: .landscape,
                                    playDirectly: true
                                )
                                .environmentObject(appState)
                            }
                        }

                        ForEach(programsByCategory, id: \.category.rawValue) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader(group.category.rawValue)
                                HorizontalProgramsRow(programs: group.programs, style: .landscape)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }
                    } else if let matchedGroup = programsByCategory.first(where: { $0.category.rawValue == activeCatRaw }) {
                        let catPrograms = matchedGroup.programs
                        let now = Date()
                        let airingNow = catPrograms.filter { p in
                            guard let start = p.startDate, let end = p.endDate else { return false }
                            return start <= now && end > now
                        }
                        let upcoming = catPrograms.filter { p in
                            guard let start = p.startDate else { return false }
                            return start > now
                        }

                        if !airingNow.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Airing Now")
                                HorizontalProgramsRow(programs: airingNow, style: .landscapeLarge)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if !upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Upcoming \(matchedGroup.category.rawValue)")
                                HorizontalProgramsRow(programs: upcoming, style: .landscape)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if airingNow.isEmpty && upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("All \(matchedGroup.category.rawValue)")
                                HorizontalProgramsRow(programs: catPrograms, style: .landscape)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .refreshable {
            await vm.refresh(appState: appState, force: true)
        }
    }
}

// MARK: - Movie Classification Engine

enum MovieCategory: String, CaseIterable, Identifiable {
    case all = "All Movies"
    case action = "Action & Adventure"
    case comedy = "Comedy"
    case drama = "Drama"
    case thriller = "Thriller & Suspense"
    case horror = "Horror"
    case scifi = "Sci-Fi & Fantasy"
    case romance = "Romance"
    case crime = "Crime"
    case animation = "Animation & Family"
    case documentary = "Documentary"
    case other = "Other Movies"

    var id: String { rawValue }
}

func detectMovieCategory(for program: JFProgram) -> MovieCategory {
    let genres = (program.genres ?? []).map { $0.lowercased() }
    let combined = "\(program.name) \(program.overview ?? "")".lowercased()

    for g in genres {
        if g.contains("horror") { return .horror }
        if g.contains("thriller") || g.contains("suspense") || g.contains("mystery") { return .thriller }
        if g.contains("science fiction") || g.contains("sci-fi") || g.contains("fantasy") { return .scifi }
        if g.contains("action") || g.contains("adventure") || g.contains("martial arts") || g.contains("western") { return .action }
        if g.contains("comedy") || g.contains("parody") || g.contains("spoof") { return .comedy }
        if g.contains("romance") || g.contains("romantic") { return .romance }
        if g.contains("crime") || g.contains("gangster") || g.contains("heist") || g.contains("noir") { return .crime }
        if g.contains("animation") || g.contains("animated") || g.contains("anime") || g.contains("family") || g.contains("children") { return .animation }
        if g.contains("documentary") || g.contains("biography") || g.contains("history") { return .documentary }
        if g.contains("drama") { return .drama }
    }

    if combined.contains("horror") || combined.contains("slasher") || combined.contains("haunted") || combined.contains("zombie") { return .horror }
    if combined.contains("thriller") || combined.contains("suspense") || combined.contains("mystery") { return .thriller }
    if combined.contains("sci-fi") || combined.contains("alien") || combined.contains("superhero") || combined.contains("galaxy") || combined.contains("fantasy") { return .scifi }
    if combined.contains("action") || combined.contains("explosive") || combined.contains("western") { return .action }
    if combined.contains("comedy") || combined.contains("hilarious") { return .comedy }
    if combined.contains("romance") || combined.contains("romantic") || combined.contains("love") { return .romance }
    if combined.contains("crime") || combined.contains("mafia") || combined.contains("detective") { return .crime }
    if combined.contains("animated") || combined.contains("pixar") || combined.contains("disney") || combined.contains("dreamworks") { return .animation }
    if combined.contains("documentary") { return .documentary }
    if combined.contains("drama") { return .drama }

    return .other
}

// MARK: - Movies Category View (Sorted by Individual Categories)

struct MoviesCategoryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedCategory: String = "All Movies"

    private var onNowPrograms: [JFProgram] {
        let now = Date()
        return vm.movies.filter { p in
            guard let start = p.startDate, let end = p.endDate else { return false }
            return start <= now && end > now
        }
    }

    private var relatedMoviesWatching: [JFItemDto] {
        vm.continueWatching.filter { item in
            item.Type.lowercased() == "movie"
        }
    }

    private var relatedRecentMovies: [JFItemDto] {
        vm.recentlyAdded.filter { item in
            item.Type.lowercased() == "movie"
        }
    }

    private var programsByCategory: [(category: MovieCategory, programs: [JFProgram])] {
        let checkOrder: [MovieCategory] = [.action, .comedy, .drama, .thriller, .horror, .scifi, .romance, .crime, .animation, .documentary, .other]
        var result: [(category: MovieCategory, programs: [JFProgram])] = []
        for cat in checkOrder {
            let matched = vm.movies.filter { detectMovieCategory(for: $0) == cat }
            if !matched.isEmpty {
                result.append((category: cat, programs: matched))
            }
        }
        return result
    }

    private var availableCategoryTitles: [String] {
        var titles = ["All Movies"]
        titles.append(contentsOf: programsByCategory.map { "\($0.category.rawValue) (\($0.programs.count))" })
        return titles
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let hasLibraryContent = !relatedMoviesWatching.isEmpty || !relatedRecentMovies.isEmpty
                if vm.movies.isEmpty && !hasLibraryContent {
                    VStack(spacing: 16) {
                        Spacer(minLength: 60)
                        Image(systemName: HomeCategory.movies.iconName)
                            .font(.system(size: 54))
                            .foregroundColor(HomeCategory.movies.accentColor.opacity(0.8))
                        Text("No Movies Currently Available")
                            .font(.title3.bold())
                            .foregroundColor(.primary)
                        Text("No movies currently scheduled in your guide.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button {
                            Task { await vm.refresh(appState: appState, force: true) }
                        } label: {
                            Label("Refresh Guide", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .tint(HomeCategory.movies.accentColor)
                        .padding(.top, 8)
                        Spacer(minLength: 80)
                    }
                } else {
                    if programsByCategory.count > 1 {
                        CategorySubFilterBar(
                            items: availableCategoryTitles,
                            selectedItem: $selectedCategory,
                            accentColor: HomeCategory.movies.accentColor
                        )
                    }

                    let activeCatRaw = selectedCategory.components(separatedBy: " (").first ?? selectedCategory
                    let isAll = activeCatRaw == "All Movies"

                    if isAll {
                        if !onNowPrograms.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Airing Now")
                                HorizontalProgramsRow(programs: onNowPrograms, style: .portrait)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if !relatedMoviesWatching.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Continue Watching Movies")
                                HorizontalLibraryItemsRow(
                                    items: relatedMoviesWatching,
                                    style: .landscape,
                                    playDirectly: true
                                )
                                .environmentObject(appState)
                            }
                        }

                        if !relatedRecentMovies.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Recently Added Movies")
                                HorizontalLibraryItemsRow(
                                    items: relatedRecentMovies,
                                    style: .portrait,
                                    playDirectly: false
                                )
                                .environmentObject(appState)
                            }
                        }

                        ForEach(programsByCategory, id: \.category.rawValue) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader(group.category.rawValue)
                                HorizontalProgramsRow(programs: group.programs, style: .portrait)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }
                    } else if let matchedGroup = programsByCategory.first(where: { $0.category.rawValue == activeCatRaw }) {
                        let catPrograms = matchedGroup.programs
                        let now = Date()
                        let airingNow = catPrograms.filter { p in
                            guard let start = p.startDate, let end = p.endDate else { return false }
                            return start <= now && end > now
                        }
                        let upcoming = catPrograms.filter { p in
                            guard let start = p.startDate else { return false }
                            return start > now
                        }

                        if !airingNow.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Airing Now")
                                HorizontalProgramsRow(programs: airingNow, style: .portrait)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if !upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Upcoming \(matchedGroup.category.rawValue)")
                                HorizontalProgramsRow(programs: upcoming, style: .portrait)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if airingNow.isEmpty && upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("All \(matchedGroup.category.rawValue)")
                                HorizontalProgramsRow(programs: catPrograms, style: .portrait)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .refreshable {
            await vm.refresh(appState: appState, force: true)
        }
    }
}

// MARK: - Sport Classification Engine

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

// MARK: - Sports Category View (Sorted by Individual Sports)

struct SportsCategoryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedSport: String = "All Sports"

    private var onNowPrograms: [JFProgram] {
        let now = Date()
        return vm.sports.filter { p in
            guard let start = p.startDate, let end = p.endDate else { return false }
            return start <= now && end > now
        }
    }

    private var programsBySport: [(sport: SportType, programs: [JFProgram])] {
        let checkOrder: [SportType] = [.football, .basketball, .baseball, .hockey, .soccer, .motorsports, .golf, .tennis, .combat, .other]
        var result: [(sport: SportType, programs: [JFProgram])] = []
        for sport in checkOrder {
            let matched = vm.sports.filter { detectSportType(for: $0) == sport }
            if !matched.isEmpty {
                result.append((sport: sport, programs: matched))
            }
        }
        return result
    }

    private var availableSportTitles: [String] {
        var titles = ["All Sports"]
        titles.append(contentsOf: programsBySport.map { "\($0.sport.rawValue) (\($0.programs.count))" })
        return titles
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if vm.sports.isEmpty {
                    VStack(spacing: 16) {
                        Spacer(minLength: 60)
                        Image(systemName: HomeCategory.sports.iconName)
                            .font(.system(size: 54))
                            .foregroundColor(HomeCategory.sports.accentColor.opacity(0.8))
                        Text("No Sports Currently Available")
                            .font(.title3.bold())
                            .foregroundColor(.primary)
                        Text("No sports events currently scheduled in your guide.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button {
                            Task { await vm.refresh(appState: appState, force: true) }
                        } label: {
                            Label("Refresh Guide", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .tint(HomeCategory.sports.accentColor)
                        .padding(.top, 8)
                        Spacer(minLength: 80)
                    }
                } else {
                    // Sub-filter pills if multiple sports exist
                    if programsBySport.count > 1 {
                        CategorySubFilterBar(
                            items: availableSportTitles,
                            selectedItem: $selectedSport,
                            accentColor: HomeCategory.sports.accentColor
                        )
                    }

                    let activeSportRaw = selectedSport.components(separatedBy: " (").first ?? selectedSport
                    let isAll = activeSportRaw == "All Sports"

                    if isAll {
                        // Airing Now Section
                        if !onNowPrograms.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Airing Now")
                                HorizontalProgramsRow(programs: onNowPrograms, style: .landscapeLarge)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        // Sections sorted by Individual Sports
                        ForEach(programsBySport, id: \.sport.rawValue) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader(group.sport.rawValue)
                                HorizontalProgramsRow(programs: group.programs, style: .landscape)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }
                    } else if let matchedGroup = programsBySport.first(where: { $0.sport.rawValue == activeSportRaw }) {
                        let sportPrograms = matchedGroup.programs
                        let now = Date()
                        let airingNow = sportPrograms.filter { p in
                            guard let start = p.startDate, let end = p.endDate else { return false }
                            return start <= now && end > now
                        }
                        let upcoming = sportPrograms.filter { p in
                            guard let start = p.startDate else { return false }
                            return start > now
                        }

                        if !airingNow.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Airing Now")
                                HorizontalProgramsRow(programs: airingNow, style: .landscapeLarge)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if !upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("Upcoming \(matchedGroup.sport.rawValue)")
                                HorizontalProgramsRow(programs: upcoming, style: .landscape)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }

                        if airingNow.isEmpty && upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                SectionHeader("All \(matchedGroup.sport.rawValue)")
                                HorizontalProgramsRow(programs: sportPrograms, style: .landscape)
                                    .environmentObject(appState)
                                    .environmentObject(vm)
                            }
                        }
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .refreshable {
            await vm.refresh(appState: appState, force: true)
        }
    }
}

// MARK: - Kids Category View

struct KidsCategoryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel

    var body: some View {
        CategoryDetailContentView(
            category: .kids,
            programs: vm.kids,
            rowStyle: .landscape,
            emptyMessage: "No kids programming currently scheduled in your guide."
        )
    }
}

// MARK: - News Network Engine

func detectNewsNetwork(from program: JFProgram) -> String {
    let channel = (program.channelName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let title = program.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let series = (program.seriesName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let combined = "\(channel) \(title) \(series)".lowercased()

    if combined.contains("cnn") { return "CNN" }
    if combined.contains("msnbc") || combined.contains("ms now") || combined.contains("msnow") { return "MS NOW" }
    if combined.contains("fox news") || combined.contains("fox business") || combined.contains("foxnews") { return "Fox News" }
    if combined.contains("nbc news") || combined.contains("cnbc") { return "NBC News" }
    if combined.contains("abc news") { return "ABC News" }
    if combined.contains("cbs news") { return "CBS News" }
    if combined.contains("bbc") { return "BBC News" }
    if combined.contains("bloomberg") { return "Bloomberg" }
    if combined.contains("newsnation") { return "NewsNation" }
    if combined.contains("newsmax") { return "Newsmax" }
    if combined.contains("c-span") || combined.contains("cspan") { return "C-SPAN" }
    if combined.contains("weather") { return "The Weather Channel" }
    if combined.contains("pbs news") || combined.contains("newshour") { return "PBS News" }
    if combined.contains("scripps") { return "Scripps News" }
    if combined.contains("sky news") { return "Sky News" }
    if combined.contains("euronews") { return "EuroNews" }

    if !channel.isEmpty {
        var cleaned = channel
        cleaned = cleaned.replacingOccurrences(of: #"\s+(HD|SD|East|West|EST|PST)$"#, with: "", options: .regularExpression)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            return cleaned
        }
    }

    return "Other News"
}

// MARK: - News Category View (Sorted by Individual Network)

struct NewsCategoryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var vm: HomeViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var nonDocNews: [JFProgram] {
        vm.news.filter { p in
            let isDoc = (p.genres ?? []).contains { g in
                let gl = g.lowercased()
                return gl.contains("documentary") || gl.contains("docuseries") || gl.contains("docudrama")
            } || p.name.localizedCaseInsensitiveContains("documentary")
              || (p.overview?.localizedCaseInsensitiveContains("documentary series") == true)
            return !isDoc
        }
    }

    private var onNowPrograms: [JFProgram] {
        let now = Date()
        return nonDocNews.filter { p in
            guard let start = p.startDate, let end = p.endDate else { return false }
            return start <= now && end > now
        }
    }

    private var programsByNetwork: [(network: String, programs: [JFProgram])] {
        var dict: [String: [JFProgram]] = [:]
        for program in nonDocNews {
            let net = detectNewsNetwork(from: program)
            dict[net, default: []].append(program)
        }
        return dict.map { (network: $0.key, programs: $0.value) }
            .sorted { $0.programs.count > $1.programs.count }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if nonDocNews.isEmpty {
                    VStack(spacing: 16) {
                        Spacer(minLength: 60)
                        Image(systemName: HomeCategory.news.iconName)
                            .font(.system(size: 54))
                            .foregroundColor(HomeCategory.news.accentColor.opacity(0.8))
                        Text("No News Currently Available")
                            .font(.title3.bold())
                            .foregroundColor(.primary)
                        Text("No news broadcasts currently scheduled in your guide.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button {
                            Task { await vm.refresh(appState: appState, force: true) }
                        } label: {
                            Label("Refresh Guide", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .tint(HomeCategory.news.accentColor)
                        .padding(.top, 8)
                        Spacer(minLength: 80)
                    }
                } else {
                    // Airing Now Section
                    if !onNowPrograms.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader("Airing Now")
                            HorizontalProgramsRow(programs: onNowPrograms, style: .landscapeLarge)
                                .environmentObject(appState)
                                .environmentObject(vm)
                        }
                    }

                    // Sections sorted by Individual Network
                    ForEach(programsByNetwork, id: \.network) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            SectionHeader(group.network)
                            HorizontalProgramsRow(programs: group.programs, style: .landscape)
                                .environmentObject(appState)
                                .environmentObject(vm)
                        }
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .refreshable {
            await vm.refresh(appState: appState, force: true)
        }
    }
}

// MARK: - HomeView

struct HomeView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var vm = HomeViewModel()

    let nowTimer = Timer.publish(every: 600, on: .main, in: .common).autoconnect()

    @State private var hasAppeared: Bool = false
    @State private var selectedCategory: HomeCategory = .all

    var body: some View {
        NavigationStack {
            ZStack {
                let hasChannels = !vm.channels.isEmpty
                let hasPrograms = !(vm.onNow.isEmpty && vm.shows.isEmpty && vm.movies.isEmpty && vm.news.isEmpty && vm.sports.isEmpty && vm.kids.isEmpty)
                let hasLibrary = !(vm.continueWatching.isEmpty && vm.upNext.isEmpty && vm.recentlyAdded.isEmpty)
                let isCompletelyEmpty = !hasChannels && !hasPrograms && !hasLibrary

                // Category Full Gradient Background
                if selectedCategory != .all {
                    selectedCategory.fullGradient(for: colorScheme)
                        .ignoresSafeArea()
                }

                if vm.isLoading && isCompletelyEmpty {
                    VStack {
                        Spacer()
                        ProgressView().scaleEffect(1.2)
                        Spacer()
                    }
                } else if vm.isOffline && isCompletelyEmpty {
                    // Offline / Error State
                    ScrollView {
                        VStack(spacing: 12) {
                            Image(systemName: "network.slash")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                                .padding(.bottom, 8)

                            Text("Cannot connect to your server. Please try again")
                                .font(.title2.bold())
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)

                            NavigationLink(destination: DownloadsView().environmentObject(appState)) {
                                Text("View Offline Downloads")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 120)
                    }
                    .refreshable { await performRefresh(force: true) }
                } else if !hasChannels && !hasLibrary {
                    // Jellyfin Not Configured State
                    ScrollView {
                        VStack(spacing: 12) {
                            Image(systemName: "pc")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                                .padding(.bottom, 8)

                            Text("Jellyfin Not Configured")
                                .font(.title2.bold())
                                .foregroundColor(.primary)

                            Text("Finish setting up your Jellyfin server with Live TV fully configured on the Admin Dashboard")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        .padding(.top, 120)
                    }
                    .refreshable { await performRefresh(force: true) }
                } else {
                    // Main Content State
                    VStack(spacing: 0) {
                        // Category Pills Bar
                        CategoryPillsBar(selectedCategory: $selectedCategory)
                            .padding(.top, 4)
                            .padding(.bottom, 6)

                        // Category Switcher Content
                        switch selectedCategory {
                        case .all:
                            allContentView(hasChannels: hasChannels, hasPrograms: hasPrograms)
                        case .recordings:
                            RecordingsView(appState: appState, embeddedInNavigation: false)
                                .environmentObject(appState)
                        case .shows:
                            ShowsCategoryView()
                                .environmentObject(appState)
                                .environmentObject(vm)
                        case .movies:
                            MoviesCategoryView()
                                .environmentObject(appState)
                                .environmentObject(vm)
                        case .sports:
                            SportsCategoryView()
                                .environmentObject(appState)
                                .environmentObject(vm)
                        case .kids:
                            KidsCategoryView()
                                .environmentObject(appState)
                                .environmentObject(vm)
                        case .news:
                            NewsCategoryView()
                                .environmentObject(appState)
                                .environmentObject(vm)
                        }
                    }
                }
            }
            .navigationTitle(customGreeting(for: appState.username))
            .toolbarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
            .task {
                guard !appState.serverURL.isEmpty else { return }
                if !hasAppeared {
                    hasAppeared = true
                    await vm.refresh(appState: appState, force: true)
                }
            }
            .onChange(of: appState.serverURL) { old, new in
                if old != new { Task { await vm.refresh(appState: appState, force: true) } }
            }
            .onChange(of: appState.isOnTheGoMode) { old, new in
                if old != new { Task { await vm.refresh(appState: appState, force: true) } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .onTheGoModeActivated)) { _ in
                Task { await vm.refresh(appState: appState, force: true) }
            }
            .onAppear {
                if (vm.isOffline || !hasAppeared) && !appState.serverURL.isEmpty {
                    hasAppeared = true
                    Task { await vm.refresh(appState: appState, force: true) }
                }
            }
            .onChange(of: appState.isLoggedIn) { old, new in
                if new {
                    hasAppeared = false
                    Task { await vm.refresh(appState: appState, force: true) }
                }
            }
            .onReceive(nowTimer) { _ in Task { await vm.refresh(appState: appState) } }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image(colorScheme == .dark ? "Logo with Text Vertical" : "Logo with Text Dark Vertical")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 125, height: 80)
                        .toolbarTitleDisplayMode(.large)
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarView()
                }
            }
        }
    }

    @ViewBuilder
    private func allContentView(hasChannels: Bool, hasPrograms: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // No Guide Data Warning
                if hasChannels && !hasPrograms {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("For the best experience, add EPG data on your Admin Dashboard")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.horizontal)
                    }
                }

                // On Now
                if !vm.onNow.isEmpty {
                    SectionHeader("On Now")
                    HorizontalProgramsRow(programs: vm.onNow, style: .landscapeLarge)
                        .environmentObject(appState)
                        .environmentObject(vm)
                        .padding(.bottom, 12)
                }

                // Channels
                if !vm.channels.isEmpty {
                    SectionHeader("Channels")
                    HorizontalChannelsRow(channels: vm.channels)
                        .environmentObject(appState)
                }

                // Continue Watching
                if !vm.continueWatching.isEmpty {
                    SectionHeader("Continue Watching")
                    HorizontalLibraryItemsRow(items: vm.continueWatching, style: .landscape, playDirectly: true)
                        .environmentObject(appState)
                }

                // Up Next
                if !vm.upNext.isEmpty {
                    SectionHeader("Up Next")
                    HorizontalLibraryItemsRow(items: vm.upNext, style: .landscape, playDirectly: true)
                        .environmentObject(appState)
                }

                // Shows Section with Gradient Background
                if !vm.shows.isEmpty {
                    CategorySectionContainer(
                        category: .shows,
                        onSeeAll: {
                            withAnimation(.easeInOut(duration: 0.22)) { selectedCategory = .shows }
                        }
                    ) {
                        HorizontalProgramsRow(programs: vm.shows, style: .landscape)
                            .environmentObject(appState)
                            .environmentObject(vm)
                    }
                }

                // Movies Section with Gradient Background
                if !vm.movies.isEmpty {
                    CategorySectionContainer(
                        category: .movies,
                        onSeeAll: {
                            withAnimation(.easeInOut(duration: 0.22)) { selectedCategory = .movies }
                        }
                    ) {
                        HorizontalProgramsRow(programs: vm.movies, style: .portrait)
                            .environmentObject(appState)
                            .environmentObject(vm)
                    }
                }

                // Sports Section with Gradient Background
                if !vm.sports.isEmpty {
                    CategorySectionContainer(
                        category: .sports,
                        onSeeAll: {
                            withAnimation(.easeInOut(duration: 0.22)) { selectedCategory = .sports }
                        }
                    ) {
                        HorizontalProgramsRow(programs: vm.sports, style: .landscape)
                            .environmentObject(appState)
                            .environmentObject(vm)
                    }
                }

                // Kids Section with Gradient Background
                if !vm.kids.isEmpty {
                    CategorySectionContainer(
                        category: .kids,
                        onSeeAll: {
                            withAnimation(.easeInOut(duration: 0.22)) { selectedCategory = .kids }
                        }
                    ) {
                        HorizontalProgramsRow(programs: vm.kids, style: .landscape)
                            .environmentObject(appState)
                            .environmentObject(vm)
                            .padding(.bottom, 4)
                    }
                }

                // News Section with Gradient Background
                if !vm.news.isEmpty {
                    CategorySectionContainer(
                        category: .news,
                        onSeeAll: {
                            withAnimation(.easeInOut(duration: 0.22)) { selectedCategory = .news }
                        }
                    ) {
                        HorizontalProgramsRow(programs: vm.news, style: .landscape)
                            .environmentObject(appState)
                            .environmentObject(vm)
                    }
                }

                // Recently Added
                if !vm.recentlyAdded.isEmpty {
                    SectionHeader("Recently Added")
                    HorizontalLibraryItemsRow(items: vm.recentlyAdded, style: .portrait, playDirectly: false)
                        .environmentObject(appState)
                        .padding(.bottom, 12)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .refreshable { await performRefresh(force: true) }
    }

    @MainActor
    private func performRefresh(force: Bool = true) async {
        await vm.refresh(appState: appState, force: force)
    }
}
