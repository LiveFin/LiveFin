//
//  AboutView.swift
//
//  LiveFin
//

import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    
    @State private var showingIconPicker = false
    
    var serverURLStripped: String {
        appState.serverURL.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Image(colorScheme == .dark ? "Logo with Text" : "Logo with Text Dark")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 240, height: 240)

                    
                    Text("Version \(appState.clientVersion)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Text("LiveFin is a Live TV client app for Jellyfin.")
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    Text("Developed by KPGamingz.")
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    Text("LiveFin is not affiliated or a part of the Jellyfin project.")
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    // Button to open the alternate icon picker
                    Button(action: {
                        showingIconPicker = true
                    }) {
                        if #available(iOS 26.0, *) {
                            Label("Change App Icon", systemImage: "app.dashed")
                                .font(.headline)
                                .foregroundColor(.white)
                                .frame(width: 250, height: 60)
                                .background(Color.red)
                                .glassEffect(in: .rect(cornerRadius: 30))
                        } else {
                            Label("Change App Icon", systemImage: "app.dashed")
                                .font(.headline)
                                .foregroundColor(.white)
                                .frame(width: 250, height: 60)
                                .background(Color.red)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)

                    StreamingQualityMenu(selection: $appState.streamingQuality)
                        .padding(.horizontal)

                    NavigationLink {
                        OnTheGoSetupView()
                            .environmentObject(appState)
                    } label: {
                        Label("On the Go Setup", systemImage: "car.fill")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 250, height: 60)
                            .background(Color.blue, in: Capsule())
                    }
                    
                    // --- AppState Info Section ---
                    VStack(alignment: .leading, spacing: 12) {
                        Divider()
                        Text("User: \(appState.username.isEmpty ? (appState.user?.name ?? "-") : appState.username)")
                            .font(.body)
                        Text("Device: \(appState.clientDevice)")
                            .font(.body)
                        Text("Server Name: \(appState.serverName.isEmpty ? "-" : appState.serverName)")
                            .font(.body)
                        Text("Server Version: \(appState.serverVersion.isEmpty ? "-" : appState.serverVersion)")
                            .font(.body)
                        Text("Server URL: \(serverURLStripped)")
                            .font(.body)
                    }
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
                .padding()
            }
            .navigationTitle("About")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark")
                    }
                }
            }
            .sheet(isPresented: $showingIconPicker) {
                AlternateIconView()
                    .presentationDetents([.medium, .large])
            }
        }
    }
}

private struct StreamingQualityMenu: View {
    @Binding var selection: StreamingQuality

    var body: some View {
        Menu {
            ForEach(StreamingQuality.allCases) { quality in
                Button {
                    selection = quality
                } label: {
                    if selection == quality {
                        Label(quality.rawValue, systemImage: "checkmark")
                    } else {
                        Text(quality.rawValue)
                    }
                }
            }
        } label: {
            if #available(iOS 26.0, *) {
                Label("Streaming Quality: \(selection.rawValue)", systemImage: "speedometer")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 250, height: 60)
                    .background(Color.blue)
                    .glassEffect(in: .rect(cornerRadius: 30))
            } else {
                Label("Streaming Quality: \(selection.rawValue)", systemImage: "speedometer")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 250, height: 60)
                    .background(Color.blue, in: Capsule())
            }
        }
        .accessibilityLabel("Streaming quality")
        .accessibilityValue(selection.rawValue)
    }
}

#Preview {
    NavigationStack {
        AboutView()
            .environmentObject(AppState())
    }
}
