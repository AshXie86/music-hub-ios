import SwiftUI

// MARK: - 通用小组件
struct ConfigHint: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "server.rack").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("先完成服务端配置").font(.headline)
            Text("到「我的 → 设置」填写服务端地址与 Token").font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

struct TrackRow: View {
    let track: Track
    @ObservedObject private var favorites = FavoritesService.shared

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if track.isVip {
                        Text("VIP").font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Color.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(.orange)
                    }
                    Text(track.title)
                        .font(.body)
                        .strikethrough(!track.isPlayable)
                        .foregroundStyle(track.isPlayable ? .primary : .secondary)
                }
                Text("\(track.artistsText) · \(track.album)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(track.durationText).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
            Button {
                favorites.toggle(track)
            } label: {
                Image(systemName: favorites.isFavorite(track) ? "star.fill" : "star")
                    .font(.body)
                    .foregroundStyle(favorites.isFavorite(track) ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.plain)
            .padding(.leading, 4)
        }
        .opacity(track.isPlayable ? 1 : 0.55)
    }
}

struct PlaylistRow: View {
    let playlist: PlaylistSummary
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list").font(.title3).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name).font(.callout).lineLimit(1)
                Text("\(playlist.trackCount) 首").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct ProgressRow: View {
    var body: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .padding(.vertical, 12)
    }
}

struct ErrorBanner: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.red)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}
