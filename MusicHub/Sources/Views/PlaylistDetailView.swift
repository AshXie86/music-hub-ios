import SwiftUI

// MARK: - 歌单详情页：云歌单 / 推荐歌单通用
struct PlaylistDetailView: View {
    let playlist: PlaylistSummary

    @State private var tracks: [Track] = []
    @State private var page = 1
    @State private var loading = false
    @State private var hasMore = true
    @State private var errorText: String?

    private let pageSize = 50

    var body: some View {
        List {
            Section {
                Button {
                    if let first = tracks.first {
                        PlayerManager.shared.play(first, in: tracks)
                    }
                } label: {
                    Label("播放全部", systemImage: "play.circle.fill")
                        .font(.headline)
                }
                .disabled(tracks.isEmpty)

                ForEach(tracks) { track in
                    TrackRow(track: track)
                        .onTapGesture {
                            PlayerManager.shared.play(track, in: tracks)
                        }
                }

                if hasMore {
                    Button {
                        Task { await loadMore() }
                    } label: {
                        if loading {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("加载更多").font(.callout)
                        }
                    }
                }

                if let errorText {
                    ErrorBanner(text: errorText)
                }
            }
        }
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadMore() }
    }

    private func loadMore() async {
        guard !loading, hasMore else { return }
        loading = true
        errorText = nil
        do {
            let newTracks = try await APIClient.shared.playlistTracks(
                id: playlist.playlistId, page: page, size: pageSize
            )
            // 追加时按 id 去重（部分接口分页会有边界重复）
            let existing = Set(tracks.map(\.id))
            tracks.append(contentsOf: newTracks.filter { !existing.contains($0.id) })
            hasMore = newTracks.count >= pageSize
            page += 1
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 本地收藏夹
struct FavoritesView: View {
    @ObservedObject private var favorites = FavoritesService.shared
    @State private var entries: [FavoriteEntry] = []

    var body: some View {
        List {
            if entries.isEmpty {
                Text("还没有收藏。点歌曲右侧的星标即可收藏。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries.map { $0.toTrack() }) { track in
                    TrackRow(track: track)
                        .onTapGesture {
                            let list = entries.map { $0.toTrack() }
                            PlayerManager.shared.play(track, in: list)
                        }
                }
            }
        }
        .navigationTitle("收藏夹")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { entries = favorites.allEntries() }
    }
}
