//
//  HomeCategory.swift
//  LiveFin
//
//  Created by KPGamingz on 9/12/25.
//

import SwiftUI

// MARK: - Home Categories

enum HomeCategory: String, CaseIterable, Identifiable {
    case all = "All"
    case recordings = "DVR"
    case shows = "Shows"
    case movies = "Movies"
    case sports = "Sports"
    case kids = "Kids"
    case news = "News"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .all: return "sparkles"
        case .shows: return "tv"
        case .movies: return "film"
        case .sports: return "sportscourt"
        case .kids: return "face.smiling"
        case .news: return "newspaper"
        case .recordings: return "record.circle"
        }
    }

    var accentColor: Color {
        switch self {
        case .all: return Color(red: 0.25, green: 0.55, blue: 1.0)
        case .shows: return Color(red: 0.65, green: 0.35, blue: 0.95)
        case .movies: return Color(red: 0.92, green: 0.25, blue: 0.35)
        case .sports: return Color(red: 0.18, green: 0.8, blue: 0.44)
        case .kids: return Color(red: 1.0, green: 0.6, blue: 0.15)
        case .news: return Color(red: 0.22, green: 0.6, blue: 1.0)
        case .recordings: return Color(red: 0.95, green: 0.25, blue: 0.25)
        }
    }

    var pillGradient: LinearGradient {
        switch self {
        case .all:
            return LinearGradient(
                colors: [Color(red: 0.25, green: 0.55, blue: 1.0), Color(red: 0.15, green: 0.4, blue: 0.85)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .shows:
            return LinearGradient(
                colors: [Color(red: 0.65, green: 0.3, blue: 0.95), Color(red: 0.45, green: 0.15, blue: 0.8)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .movies:
            return LinearGradient(
                colors: [Color(red: 0.95, green: 0.25, blue: 0.35), Color(red: 0.75, green: 0.1, blue: 0.2)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .sports:
            return LinearGradient(
                colors: [Color(red: 0.18, green: 0.8, blue: 0.44), Color(red: 0.08, green: 0.55, blue: 0.3)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .kids:
            return LinearGradient(
                colors: [Color(red: 1.0, green: 0.65, blue: 0.15), Color(red: 0.95, green: 0.38, blue: 0.4)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .news:
            return LinearGradient(
                colors: [Color(red: 0.22, green: 0.65, blue: 1.0), Color(red: 0.1, green: 0.38, blue: 0.85)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .recordings:
            return LinearGradient(
                colors: [Color(red: 0.95, green: 0.25, blue: 0.25), Color(red: 0.75, green: 0.1, blue: 0.15)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    func fullGradient(for colorScheme: ColorScheme) -> LinearGradient {
        let isDark = colorScheme == .dark
        let topOpacity = isDark ? 0.42 : 0.24
        let midOpacity = isDark ? 0.22 : 0.12

        switch self {
        case .all:
            return LinearGradient(colors: [.clear, .clear], startPoint: .top, endPoint: .bottom)
        case .shows:
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.52, green: 0.18, blue: 0.88).opacity(topOpacity), location: 0.0),
                    .init(color: Color(red: 0.32, green: 0.1, blue: 0.6).opacity(midOpacity), location: 0.38),
                    .init(color: Color.clear, location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .movies:
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.88, green: 0.12, blue: 0.22).opacity(topOpacity), location: 0.0),
                    .init(color: Color(red: 0.52, green: 0.06, blue: 0.16).opacity(midOpacity), location: 0.38),
                    .init(color: Color.clear, location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .sports:
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.08, green: 0.72, blue: 0.38).opacity(topOpacity), location: 0.0),
                    .init(color: Color(red: 0.04, green: 0.42, blue: 0.24).opacity(midOpacity), location: 0.38),
                    .init(color: Color.clear, location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .kids:
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 1.0, green: 0.58, blue: 0.12).opacity(topOpacity), location: 0.0),
                    .init(color: Color(red: 0.95, green: 0.3, blue: 0.45).opacity(midOpacity), location: 0.38),
                    .init(color: Color.clear, location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .news:
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.14, green: 0.55, blue: 1.0).opacity(topOpacity), location: 0.0),
                    .init(color: Color(red: 0.08, green: 0.28, blue: 0.65).opacity(midOpacity), location: 0.38),
                    .init(color: Color.clear, location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .recordings:
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 0.88, green: 0.15, blue: 0.15).opacity(topOpacity), location: 0.0),
                    .init(color: Color(red: 0.55, green: 0.08, blue: 0.1).opacity(midOpacity), location: 0.38),
                    .init(color: Color.clear, location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    func sectionGradient(for colorScheme: ColorScheme) -> LinearGradient {
        let isDark = colorScheme == .dark
        let op1 = isDark ? 0.24 : 0.14
        let op2 = isDark ? 0.08 : 0.04

        switch self {
        case .all:
            return LinearGradient(colors: [.clear, .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .shows:
            return LinearGradient(
                colors: [Color.purple.opacity(op1), Color.indigo.opacity(op2), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .movies:
            return LinearGradient(
                colors: [Color(red: 0.88, green: 0.15, blue: 0.25).opacity(op1), Color(red: 0.5, green: 0.05, blue: 0.15).opacity(op2), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .sports:
            return LinearGradient(
                colors: [Color(red: 0.1, green: 0.68, blue: 0.36).opacity(op1), Color(red: 0.05, green: 0.4, blue: 0.2).opacity(op2), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .kids:
            return LinearGradient(
                colors: [Color(red: 1.0, green: 0.58, blue: 0.12).opacity(op1), Color(red: 0.95, green: 0.32, blue: 0.42).opacity(op2), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .news:
            return LinearGradient(
                colors: [Color(red: 0.16, green: 0.52, blue: 0.98).opacity(op1), Color(red: 0.06, green: 0.25, blue: 0.62).opacity(op2), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .recordings:
            return LinearGradient(
                colors: [Color(red: 0.88, green: 0.15, blue: 0.15).opacity(op1), Color(red: 0.5, green: 0.05, blue: 0.1).opacity(op2), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}
