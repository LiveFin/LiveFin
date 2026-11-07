//
//  OnTheGoSetupView.swift
//
//  LiveFin
//

import SwiftUI

struct OnTheGoSetupView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openURL) private var openURL

    private var hasValidAlternativeURL: Bool {
        let value = appState.alternativeServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https"].contains(scheme) && url.host != nil
    }

    var body: some View {
        Form {
            Section("Remote Server") {
                Text("Add a remote address for your existing Jellyfin server. LiveFin automatically uses it when your primary server can’t be reached.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                TextField("Remote Jellyfin URL", text: $appState.alternativeServerURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .autocorrectionDisabled()
            }

            Section("Recommended") {
                Button("Use Tailscale for a private remote connection") {
                    guard let tailscaleURL = URL(string: "https://tailscale.com/") else { return }
                    openURL(tailscaleURL)
                }
            }

            Section {
                if appState.isOnTheGoMode {
                    Button("Turn Off On the Go", role: .destructive) {
                        Task { @MainActor in
                            appState.setOnTheGoMode(false)
                        }
                    }
                } else {
                    Button("Enable On the Go") {
                        Task { @MainActor in
                            appState.setOnTheGoMode(true)
                        }
                    }
                    .disabled(!hasValidAlternativeURL)
                }
            } footer: {
                if appState.isOnTheGoMode {
                    Text("LiveFin is currently using your remote server.")
                } else {
                    Text("Enter a valid http or https URL to enable On the Go mode.")
                }
            }
        }
        .navigationTitle("On the Go")
    }
}

#Preview {
    NavigationStack {
        OnTheGoSetupView()
            .environmentObject(AppState())
    }
}
