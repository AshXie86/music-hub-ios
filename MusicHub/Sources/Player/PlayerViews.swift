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
    @State private var showLyrics = false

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

                // 封面与歌词页：Apple Music 式过渡——封面放大淡出，歌词轻微上浮淡入
                ZStack {
                    if showLyrics {
                        LyricsView(track: track, onToggle: toggleLyrics)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .offset(y: 28)),
                                removal: .opacity))
                    } else {
                        cover(track)
                            .aspectRatio(1, contentMode: .fit)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.95)),
                                removal: .opacity.combined(with: .scale(scale: 1.2))))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 32)
                .onTapGesture { toggleLyrics() }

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
                .contentShape(Rectangle())
                .padding(.horizontal, 32)
                .onTapGesture {
                    // 歌词模式下点歌名区域返回封面（用户的自然直觉）；
                    // 封面模式下不响应，避免误触切走。星星按钮有自己的手势，优先级更高不受影响
                    if showLyrics { toggleLyrics() }
                }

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

    /// 封面 ↔ 歌词页的切换动画：弹性曲线，比线性 ease 更接近 Apple Music 的手感
    private func toggleLyrics() {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { showLyrics.toggle() }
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

// MARK: - 歌词解析（LRC → 时间轴数组）
enum LyricsParser {
    /// 解析 "[mm:ss.xx] 文本" 格式，支持一行多个时间戳；ti:/by:/offset: 等非时间标签自动跳过
    static func parse(_ lrc: String) -> [(time: Double, text: String)] {
        var entries: [(time: Double, text: String)] = []
        for raw in lrc.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            var rest = String(raw).trimmingCharacters(in: .whitespaces)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = String(rest[rest.index(after: rest.startIndex)..<close])
                rest = String(rest[rest.index(after: close)...])
                if let t = parseTime(tag) { times.append(t) }
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            guard !times.isEmpty, !text.isEmpty else { continue }
            for t in times { entries.append((t, text)) }
        }
        return entries.sorted { $0.time < $1.time }
    }

    /// 原文/译文按时间对齐的 key（厘秒取整，容忍浮点误差）
    static func timeKey(_ seconds: Double) -> Int {
        Int((seconds * 100).rounded())
    }

    private static func parseTime(_ tag: String) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
        return m * 60 + s
    }
}

// MARK: - 歌词视图（全屏播放页点封面进入）
struct LyricsView: View {
    @ObservedObject var player = PlayerManager.shared
    let track: Track
    let onToggle: () -> Void   // 点歌词空白处返回封面（ScrollView 会拦截外层手势，必须由内部处理）

    @State private var lines: [(time: Double, text: String)] = []
    @State private var lineIDs: [Int] = []
    @State private var translations: [Int: String] = [:]
    @State private var loadError: String?
    @State private var isLoading = true
    @State private var didInitialScroll = false

    var body: some View {
        Group {
            if isLoading {
                ProgressRow()
            } else if let error = loadError {
                VStack(spacing: 8) {
                    Image(systemName: "music.quarantine").font(.largeTitle).foregroundStyle(.secondary)
                    Text(error).font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            } else if lineIDs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.secondary)
                    Text("暂无歌词").font(.callout).foregroundStyle(.secondary)
                }
            } else {
                lyricList
            }
        }
        .task(id: track.id) { await load() }
    }

    private var lyricList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    // 点空白处返回封面；歌词行自己的手势优先级更高，仍用于跳转进度
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { onToggle() }

                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(zip(lineIDs, lines)), id: \.0) { lineID, line in
                            VStack(alignment: .leading, spacing: 4) {
                                // 统一字号（Apple Music 式）：所有行同尺寸，仅用字重与亮度区分当前行，
                                // 从根源上消除字号切换导致的行高跳变
                                Text(line.text)
                                    .font(.title3)
                                    .fontWeight(lineID == currentLine ? .bold : .regular)
                                    .foregroundStyle(lineID == currentLine ? Color.primary : Color.secondary)
                                if let tr = translations[LyricsParser.timeKey(line.time)], !tr.isEmpty {
                                    Text(tr).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { player.seek(to: line.time) }
                            .id(lineID)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 40)
                    // 当前行切换时，行高变化与颜色渐变平滑过渡，而非瞬间跳变
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: currentLine)
                }
            }
            // 顶部/底部渐进淡出（Apple Music 同款），消除歌词贴近边缘时的硬截断感
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.10),
                        .init(color: .black, location: 0.90),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .onChange(of: currentLine, initial: true) { _, newValue in
                guard let newValue else { return }
                if !didInitialScroll {
                    // 进入歌词页时先无声定位到当前行，不播动画
                    didInitialScroll = true
                    DispatchQueue.main.async { proxy.scrollTo(newValue, anchor: .center) }
                } else {
                    scheduleScroll(newValue, proxy: proxy)
                }
            }
        }
    }

    /// 方案 B 连续滚动：每行滑到锚定位的动画时长 = 该行的净时长（到下一行为止）
    /// 减去检测延迟（进度每 0.5s 更新，行可能已开始了 lag 秒），线性动画首尾相接 → 匀速传送带。
    /// seek 后 lag 变大、时长自动收缩，0.2s 内快速归位；暂停时不产生新调度，无需特判
    private func scheduleScroll(_ lineID: Int, proxy: ScrollViewProxy) {
        guard lines.indices.contains(lineID) else { return }
        let start = lines[lineID].time
        let span: Double
        if lineID + 1 < lines.count {
            // 行净时长；超长间隔（间奏）封顶 8s：滑到位后停住等下一行
            span = min(max(0.3, lines[lineID + 1].time - start), 8)
        } else {
            span = 4  // 最后一行按 4s 滑到位
        }
        let lag = min(max(player.currentTime - start, 0), span)
        let duration = max(0.2, span - lag)
        withAnimation(.linear(duration: duration)) {
            proxy.scrollTo(lineID, anchor: .center)
        }
    }

    /// 当前行 = 最后一行 time <= currentTime；歌词 ~100 行量级，线性扫足够
    private var currentLine: Int? {
        guard !lineIDs.isEmpty else { return nil }
        let t = player.currentTime
        var current: Int?
        for (index, line) in lines.enumerated() where line.time <= t {
            current = index
        }
        return current
    }

    private func load() async {
        isLoading = true
        loadError = nil
        didInitialScroll = false
        do {
            let lrc = try await APIClient.shared.lyrics(trackId: track.trackId)
            let parsed = LyricsParser.parse(lrc.synced)
            // 上游对无歌词/纯音乐曲目返回 "[00:00.00]暂无歌词" 之类占位行，当作无歌词处理
            if parsed.count == 1, parsed[0].text.contains("暂无") || parsed[0].text.contains("纯音乐") {
                lines = []
                lineIDs = []
            } else {
                lines = parsed
                lineIDs = Array(0..<parsed.count)
            }
            var tr: [Int: String] = [:]
            for line in LyricsParser.parse(lrc.translation) {
                tr[LyricsParser.timeKey(line.time)] = line.text
            }
            translations = tr
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}
