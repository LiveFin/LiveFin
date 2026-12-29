//
//  LiveFin_tvOSApp.swift
//  LiveFin tvOS
//
//  Created by KPGamingz on 12/13/25.
//

import SwiftUI
import AVFoundation

@main
struct LiveFin_tvOSApp: App {
    // 1. Initialize your shared, unified AppState
    @StateObject private var appState = AppState()

    init() {
        configureAudioSession()
    }

    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Failed to configure AVAudioSession for playback & PiP: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            // 2. Launch your custom TVRootView instead of the CoreData ContentView
            TVRootView()
                .environmentObject(appState)
        }
    }
}
