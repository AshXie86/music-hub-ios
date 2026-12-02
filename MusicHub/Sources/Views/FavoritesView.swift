import SwiftUI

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
