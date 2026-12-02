import SwiftUI

// MARK: - 主页：每日推荐 + 推荐歌单
struct HomeView: View {
    @State private var dailyTracks: [Track] = []
    @State private var playlists: [PlaylistSummary] = []
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !APIClient.shared.isConfigured {
                        ConfigHint()
                    } else {
                        section("每日推荐") {
                            if loading && dailyTracks.isEmpty {
                                ProgressRow()
                            } else {
                                ForEach(dailyTracks) { track in
                                    TrackRow(track: track)
                                        .onTapGesture {
                                            PlayerManager.shared.play(track, in: dailyTracks)
                                        }
                                }
                            }
                        }
                        section("推荐歌单") {
                            ForEach(playlists) { pl in
                                NavigationLink {
                                    PlaylistDetailView(playlist: pl)
                                } label: {
                                    PlaylistRow(playlist: pl)
                                }
                            }
                        }
                    }
                    if let errorText {
                        ErrorBanner(text: errorText)
                    }
                }
                .padding(.horizontal)
            }
            .navigationTitle("主页")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        guard APIClient.shared.isConfigured else { return }
        loading = true
        errorText = nil
        // 两个请求各自成败：每日推荐需要登录态、失败是常态，不能连坐推荐歌单（它有匿名降级）
        async let songs = APIClient.shared.recommendSongs()
        async let pls = APIClient.shared.recommendPlaylists()
        do {
            dailyTracks = try await songs
        } catch {
            errorText = error.localizedDescription
        }
        do {
            playlists = try await pls
        } catch {
            errorText = errorText ?? error.localizedDescription
        }
        loading = false
    }

    @ViewBuilder
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold))
            content()
        }
    }
}
