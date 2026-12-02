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
    @State private var quality = AudioQuality.current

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

                // 音质：放在标题与进度条之间（进度条/播放模块随之下移）；
                // 无损与 Hi-Res 为付费权益档位，按钮切换为黑金"尊贵款"，其余档位常规材质
                Menu {
                    ForEach(AudioQuality.allCases) { q in
                        Button {
                            quality = q
                            player.applyQuality(q)
                        } label: {
                            HStack {
                                Text("\(q.displayName) · \(q.detail)")
                                if q == quality { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform")
                        Text(quality.displayName)
                    }
                    .font(.caption.weight(.semibold))
                }
                .foregroundStyle(isPremiumQuality ? AnyShapeStyle(goldGradient) : AnyShapeStyle(Color.primary))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    if isPremiumQuality {
                        Capsule().fill(Color.black.opacity(0.88))
                            .overlay(Capsule().strokeBorder(goldGradient, lineWidth: 0.8))
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }
                }
                // 取流进行中忽略切换：loadAndPlay 的进度清零会让回跳错位
                .disabled(player.isLoadingStream)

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

    /// 无损与 Hi-Res 是付费权益档位，按钮用黑金配色突出"尊贵感"
    private var isPremiumQuality: Bool {
        quality == .lossless || quality == .hires
    }

    /// 黑金款的金色渐变（亮金 → 深金 → 亮金），文字与描边共用
    private var goldGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.92, green: 0.76, blue: 0.38),
                Color(red: 0.72, green: 0.55, blue: 0.20),
                Color(red: 0.95, green: 0.82, blue: 0.48),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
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

// MARK: - 歌词视图（全屏播放页点封面进入）· Apple Music 式手动定位渲染
/// 架构说明：逐行错峰波浪在滚动容器里物理上不可能（容器内所有行刚性连接），
/// 因此放弃 ScrollView/scrollTo，改为固定容器 + 单一锚点状态 + 每行独立弹簧动画。
/// 代价是失去懒加载，用"只渲染视口 ±1.5 行"的裁剪弥补（手动定位后裁剪条件是现成的）。
struct LyricsView: View {
    @ObservedObject var player = PlayerManager.shared
    let track: Track
    let onToggle: () -> Void   // 点歌词空白处返回封面（须由内部处理，外层手势会被拦截）

    // 数据
    @State private var lines: [(time: Double, text: String)] = []
    @State private var translations: [Int: String] = [:]
    @State private var loadError: String?
    @State private var isLoading = true

    // 手动定位渲染状态
    @State private var anchorLine: Int?          // 视觉锚点行（追踪暂停时可能落后于 currentLine）
    @State private var containerHeight: CGFloat = 0
    @State private var dragOffset: CGFloat = 0   // 手动拖拽的内容位移
    @State private var isDragging = false
    @State private var resumePending = false     // 松手后等待 2.5s 自动恢复期间
    @State private var resumeTask: Task<Void, Never>?
    @State private var didInitialPlace = false
    @State private var lastDragTranslation: CGFloat = 0

    private let anchorRatio: CGFloat = 0.28 // 规范 3：锚点 = 容器顶部往下 28%

    // 双字号策略：有翻译时 20pt（title3），无翻译时 1.5 倍 30pt，行高同步加大避免整页空旷
    private var hasAnyTranslation: Bool { translations.values.contains { !$0.isEmpty } }
    private var lyricFontSize: CGFloat { hasAnyTranslation ? 20 : 30 }
    // 行高恒定：字号放大 1.5 倍时行高不再同步放大（30pt 两行折行 ~71pt，72 行高恰好容纳）
    private let rowH: CGFloat = 72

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
            } else if lines.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list").font(.largeTitle).foregroundStyle(.secondary)
                    Text("暂无歌词").font(.callout).foregroundStyle(.secondary)
                }
            } else {
                lyricCanvas
            }
        }
        .task(id: track.id) { await load() }
        .onDisappear { resumeTask?.cancel() }
    }

    // MARK: 画布：固定高度容器 + 逐行手动定位

    private var lyricCanvas: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // 可见行基本铺满窗口，极少触达；保底：点到这里返回封面
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { onToggle() }

                ForEach(visibleLineIDs, id: \.self) { i in
                    lyricRow(i)
                }
            }
            .contentShape(Rectangle())
            .gesture(dragGesture)
            // 顶部/底部渐进淡出，与景深模糊共存，作为边缘兜底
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
            .onChange(of: geo.size.height, initial: true) { _, h in
                containerHeight = h
            }
            .onChange(of: currentLine, initial: true) { _, newValue in
                guard let newValue else { return }
                if !didInitialPlace {
                    // 首次定位：无动画瞬移到位（动画修饰符在 didInitialPlace=false 时为 nil）
                    anchorLine = newValue
                    // 同一事务里 flag 已可见，延后一拍才打开动画，避免首屏弹跳
                    DispatchQueue.main.async { didInitialPlace = true }
                } else if !isDragging && !resumePending {
                    // 规范 5：手动浏览期间暂停自动追踪
                    anchorLine = newValue
                }
            }
        }
    }

    private func lyricRow(_ i: Int) -> some View {
        let isCurrent = (i == currentLine)
        let dist = abs(i - (currentLine ?? i))
        return VStack(alignment: .leading, spacing: 4) {
            Text(lines[i].text)
                .font(.system(size: lyricFontSize))
                .fontWeight(isCurrent ? .bold : .regular)
                // 字重是离散属性，禁止任何动画域（位置弹簧/景深弹簧）对它插值——
                // 两种动画抢同一属性会导致粗体短暂失效又弹回的"抽搐"（真机反馈修复）
                .transaction { $0.animation = nil }
                .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                .lineLimit(2)
            if let tr = translations[LyricsParser.timeKey(lines[i].time)], !tr.isEmpty {
                Text(tr)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: rowH, alignment: .center)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 规范 4：景深——当前行 1.0/无模糊，其余 0.45 透明度/0.95 缩放/1.0~2.5pt 模糊；
        // 缩放锚点必须 .leading，防止左对齐文字缩放时水平晃动
        .scaleEffect(isCurrent ? 1.0 : 0.95, anchor: .leading)
        .blur(radius: blurRadius(isCurrent: isCurrent, distance: dist))
        .opacity(isCurrent ? 1.0 : 0.45)
        .contentShape(Rectangle())
        .onTapGesture { seekToLine(i) }
        .offset(y: offsetY(for: i))
        // 规范 1 + 2：位移用高阻尼弹簧 + 与索引距离成正比的错峰延迟（波浪牵引感）；
        // 首次定位与拖拽期间不动画（跟手）
        .animation(
            (!didInitialPlace || isDragging) ? nil :
                .spring(response: 0.55, dampingFraction: 0.82)
                .delay(Double(min(dist, 7)) * 0.035),
            value: anchorLine
        )
        // 景深状态过渡：弹簧、无错峰
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: currentLine)
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: isDragging)
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: resumePending)
    }

    private func offsetY(for i: Int) -> CGFloat {
        let anchorY = CGFloat(anchorLine ?? 0) * rowH
        return CGFloat(i) * rowH - anchorY + containerHeight * anchorRatio + dragOffset - rowH / 2
    }

    private func blurRadius(isCurrent: Bool, distance: Int) -> CGFloat {
        // 拖拽中与松手后的 2.5s 阅读窗口内都保持无模糊：
        // 松手即恢复模糊会让用户看不清想点哪一行（真机反馈修复）
        if isDragging || resumePending || isCurrent { return 0 }
        return CGFloat(min(1.0 + Double(distance) * 0.25, 2.5))
    }

    private var visibleLineIDs: [Int] {
        guard let anchor = anchorLine, !lines.isEmpty else { return [] }
        let anchorY = CGFloat(anchor) * rowH
        let base = containerHeight * anchorRatio + dragOffset
        // 行中心落在视口上下各扩 1.5 行内的才渲染
        let lo = Int(((-rowH * 1.5 - base) / rowH).rounded(.up)) + anchor
        let hi = Int(((containerHeight + rowH * 1.5 - base) / rowH).rounded(.down)) + anchor
        let clampedLo = max(0, lo)
        let clampedHi = min(lines.count - 1, hi)
        return clampedLo <= clampedHi ? Array(clampedLo...clampedHi) : []
    }

    // MARK: 手势（规范 5）：拖拽暂停追踪并去模糊；松手 2.5s 后弹簧回归锚点

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { g in
                if !isDragging {
                    isDragging = true
                    resumeTask?.cancel()
                    resumePending = false
                }
                let delta = g.translation.height - lastDragTranslation
                lastDragTranslation = g.translation.height
                dragOffset = clampDrag(dragOffset + delta)
            }
            .onEnded { g in
                isDragging = false
                lastDragTranslation = 0
                // 惯性收尾：预测终点减半防过冲，交给弹簧衰减
                let predicted = g.predictedEndTranslation.height - g.translation.height
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
                    dragOffset = clampDrag(dragOffset + predicted * 0.5)
                }
                resumePending = true
                resumeTask = Task {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        resumePending = false
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
                            dragOffset = 0
                            anchorLine = currentLine   // 恢复跟随并回归锚点
                        }
                    }
                }
            }
    }

    private func clampDrag(_ v: CGFloat) -> CGFloat {
        guard let anchor = anchorLine else { return 0 }
        let anchorY = CGFloat(anchor) * rowH
        let contentH = CGFloat(lines.count) * rowH
        return min(max(v, anchorY - contentH + rowH), anchorY)
    }

    private func seekToLine(_ i: Int) {
        // seek 内部会同步写回 currentTime → currentLine 即刻更新；
        // 手动浏览中点歌词也强制恢复跟随并居中到锚点
        resumeTask?.cancel()
        resumePending = false
        isDragging = false
        player.seek(to: lines[i].time)
        anchorLine = i
        withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
            dragOffset = 0
        }
    }

    /// 当前行 = 最后一行 time <= currentTime；歌词 ~100 行量级，线性扫足够
    private var currentLine: Int? {
        guard !lines.isEmpty else { return nil }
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
        didInitialPlace = false
        anchorLine = nil
        dragOffset = 0
        resumeTask?.cancel()
        resumePending = false
        isDragging = false
        do {
            let lrc = try await APIClient.shared.lyrics(trackId: track.trackId)
            let parsed = LyricsParser.parse(lrc.synced)
            // 上游对无歌词/纯音乐曲目返回 "[00:00.00]暂无歌词" 之类占位行，当作无歌词处理
            if parsed.count == 1, parsed[0].text.contains("暂无") || parsed[0].text.contains("纯音乐") {
                lines = []
            } else {
                lines = parsed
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
