//
//  TVChannelsView.swift
//  LiveFin
//
//  Created by KPGamingz on 7/17/26.
//

import SwiftUI

struct TVChannelsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var homeVM: HomeViewModel
    @EnvironmentObject var coordinator: GlobalPlayerCoordinator

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 260), spacing: 40)]

    var body: some View {
        NavigationStack {
            Group {
                if homeVM.channels.isEmpty && homeVM.isLoading {
                    ProgressView().scaleEffect(1.4)
                } else if homeVM.channels.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "tv.slash").font(.system(size: 72)).foregroundColor(.secondary)
                        Text("No channels found").font(.system(size: 36, weight: .bold))
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 40) {
                            ForEach(homeVM.channels) { channel in
                                Button {
                                    coordinator.startChannelPlayback(channel, appState: appState, fullScreen: true)
                                } label: {
                                    channelTile(channel)
                                }
                                .buttonStyle(.card)
                            }
                        }
                        .padding(60)
                    }
                }
            }
            .navigationTitle("Channels")
            .task {
                guard homeVM.channels.isEmpty, !appState.serverURL.isEmpty else { return }
                await homeVM.refresh(appState: appState, force: true)
            }
        }
    }

    private func channelTile(_ channel: JFChannel) -> some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                ChannelImageView(
                    baseUrl: appState.serverURL,
                    apiKey: appState.apiKey,
                    channelId: channel.id
                )
                .frame(width: 220, height: 130)
                .background(Color.secondary.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if channel.isFavorite {
                    Image(systemName: "heart.fill")
                        .foregroundColor(.red)
                        .font(.system(size: 18, weight: .semibold))
                        .padding(6)
                        .background(Color.black.opacity(0.5))
                        .clipShape(Circle())
                        .padding(6)
                }
            }

            Text(channel.name)
                .font(.system(size: 24, weight: .semibold))
                .lineLimit(1)
                .frame(width: 220)
        }
    }
}
