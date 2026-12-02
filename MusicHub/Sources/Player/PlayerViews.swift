import SwiftUI

// MARK: - Mini Player：tabViewBottomAccessory 内容（系统提供 Liquid Glass 底）
struct MiniPlayerBar: View {
    @ObservedObject var player = PlayerManager.shared

    var body: some View {
        if let track = player.currentTrack {
            VStack(spacing: 2) {
                // 细进度线
                GeometryReader { geo in
                    Capsule()
                        .fill(Color.accentColor.opacity(0.7))
                        .frame(width: geo.size.width * progressFraction, height: 2)
                }
                .frame(height: 2)

                HStack(spacing: 12) {
                    coverView(track)
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 7))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.footnote.weight(.medium)).lineLimit(1)
                        Text(track.artistsText).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }

                    Spacer()

                    if player.isLoadingStream {
                        ProgressView().controlSize(.small)
                    } else {
                        Button {
                            player.togglePlayPause()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        player.playNext()
                    } label: {
                        Image(systemName: "forward.end.fill").font(.body)
                    }
                    .buttonStyle(.plain)
                    .disabled(player.queue.count < 2)
                    .opacity(player.queue.count < 2 ? 0.4 : 1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                player.showFullPlayer = true
            }
        } else {
            // 空闲态：占位 accessory，保持 tab bar 高度稳定
            HStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.footnote)
                Text("未在播放")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private func coverView(_ track: Track) -> some View {
        if let cover = track.coverUrl, let url = URL(string: cover) {
            AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: {
                Color.secondary.opacity(0.15)
            }
        } else {
            Color.secondary.opacity(0.15)
                .overlay(Image(systemName: "music.note").foregroundStyle(.secondary))
        }
    }

    private var progressFraction: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    private var currentTime: Double { player.currentTime }
    private var duration: Double { player.duration }
}

// MARK: - 全屏播放页
struct FullPlayerView: View {
    @ObservedObject var player = PlayerManager.shared
    @ObservedObject private var favorites = FavoritesService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 28) {
            if let track = player.currentTrack {
                // 顶部的小横条就是关闭键：之前全屏页只能靠下滑退出
                Button {
                    dismiss()
                } label: {
                    Capsule().fill(Color.secondary.opacity(0.4))
                        .frame(width: 40, height: 5)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 8)

                // 封面
                cover(track)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .padding(.horizontal, 32)

                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Text(track.title)
                            .font(.title2.weight(.semibold))
                            .lineLimit(1)
                        Button {
                            favorites.toggle(track)
                        } label: {
                            Image(systemName: favorites.isFavorite(track) ? "star.fill" : "star")
                                .font(.title3)
                                .foregroundStyle(favorites.isFavorite(track) ? Color.yellow : Color.secondary)
                        }
                    }
                    Text("\(track.artistsText) — \(track.album)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 32)

                // 进度条
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { player.currentTime },
                            set: { player.seek(to: $0) }
                        ),
                        in: 0...max(player.duration, 1)
                    )
                    HStack {
                        Text(timeText(player.currentTime))
                        Spacer()
                        Text(timeText(player.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 32)

                // 控制区
                HStack(spacing: 44) {
                    Button {
                        player.playPrevious()
                    } label: {
                        Image(systemName: "backward.end.fill").font(.title2)
                    }

                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: playIcon)
                            .font(.system(size: 36))
                            .frame(width: 76, height: 76)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    // 取流中 player 里还是上一首的 item，此时点击只能作壁上观
                    .disabled(player.isLoadingStream)

                    Button {
                        player.playNext()
                    } label: {
                        Image(systemName: "forward.end.fill").font(.title2)
                    }
                    .disabled(player.queue.count < 2)
                    .opacity(player.queue.count < 2 ? 0.4 : 1)
                }

                if let error = player.errorText {
                    Text(error).font(.caption).foregroundStyle(.red)
                        .padding(.horizontal, 24)
                        .multilineTextAlignment(.center)
                }

                Spacer(minLength: 24)
            } else {
                Spacer()
                Text("没有正在播放的歌曲").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
    }

    private var playIcon: String {
        player.isLoadingStream ? "circle.dotted" : (player.isPlaying ? "pause.fill" : "play.fill")
    }

    @ViewBuilder
    private func cover(_ track: Track) -> some View {
        if let cover = track.coverUrl, let url = URL(string: cover) {
            AsyncImage(url: url) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.12)
                    .overlay(Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary))
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
        } else {
            RoundedRectangle(cornerRadius: 20)
                .fill(Color.secondary.opacity(0.12))
                .overlay(Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary))
        }
    }

    private func timeText(_ t: Double) -> String {
        let s = max(0, Int(t))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
