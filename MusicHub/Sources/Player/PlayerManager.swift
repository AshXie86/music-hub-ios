import AVFoundation
import MediaPlayer

// MARK: - 播放内核：队列/历史管理 + AVPlayer + 锁屏控制
@MainActor
final class PlayerManager: ObservableObject {
    static let shared = PlayerManager()

    @Published var currentTrack: Track?
    /// 当前 + 待播：queue.first 即正在播放的曲目
    @Published var queue: [Track] = []
    /// 已播历史（最近在末尾），供「上一首」回退；超过 historyLimit 时丢弃最早的
    @Published private(set) var history: [Track] = []
    /// 播放意图：由 player.timeControlStatus 派生（.playing / .waiting 都算"在播"），不再手工维护
    @Published private(set) var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isLoadingStream = false
    @Published var showFullPlayer = false
    @Published var errorText: String?

    /// 单 item 播放器：队列是我们自己管的 Swift 数组，从未用到 AVQueuePlayer 的多 item 预缓冲，
    /// 用 AVPlayer 更诚实也更轻
    private let player = AVPlayer()
    /// 取流只认协议，不认具体平台：PlayerManager 不知道网易云/QQ 的存在
    private let streamResolver: StreamResolving
    private static let historyLimit = 100
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    /// 当前取流任务句柄：新播放/切歌时取消上一个，防止旧响应覆盖新曲目
    private var loadTask: Task<Void, Never>?
    /// 音质切换的进度回跳任务：只在等待取流落定的窗口内存活（见 applyQuality）
    private var qualityReloadTask: Task<Void, Never>?
    /// 已成功装载的 item：时间回调/播完回调只认它，过滤换曲期间旧 item 的残留事件
    private var loadedItem: AVPlayerItem?
    private var timeStatusObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    /// 用户播放意图：主动播放=true，主动暂停/停止/失败=false；系统替我们暂停（来电/拔耳机）时保持不变，
    /// 用于中断结束后判断是否应恢复——不依赖"系统先暂停还是先发通知"的顺序
    private var wantsToPlay = false
    /// 锁屏封面缓存（key = coverUrl）；inFlight 防止同一张封面重复下载
    private var artworkCache: [String: MPMediaItemArtwork] = [:]
    private var artworkInFlight: Set<String> = []

    private init(streamResolver: StreamResolving = APIClient.shared) {
        self.streamResolver = streamResolver
        configureAudioSession()
        setupRemoteCommands()
        addPeriodicTimeObserver()

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            // object: nil 会收到进程内所有 item 的播完通知；只认当前已装载的 item，
            // 避免已被移除的旧 item 误触发切歌
            guard let item = note.object as? AVPlayerItem else { return }
            Task { @MainActor in
                guard let self, item === self.loadedItem else { return }
                self.playNext(auto: true)
            }
        }

        // 播放状态以 player 为唯一事实来源（KVO 回调可能在任意线程，统一跳回主线程）
        timeStatusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.syncPlayState() }
        }

        // 中断（来电 / Siri / 其他 app 抢占）：系统会替我们暂停；结束时若系统允许且用户本意是在播则恢复
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            Task { @MainActor in self?.handleInterruption(note) }
        }

        // 路由变化（拔耳机 / 连蓝牙）：AVPlayer 自己会暂停，这里只保证 isPlaying 跟着同步
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.syncPlayState() }
        }
    }

    // MARK: 状态同步
    /// .playing 与 .waitingToPlayAtSpecifiedRate（缓冲中但有播放意图）都算"在播"
    private func syncPlayState() {
        isPlaying = player.timeControlStatus != .paused
    }

    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            player.pause()
        case .ended:
            let optionsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            if wantsToPlay, options.contains(.shouldResume), currentTrack != nil {
                activateAudioSession()
                player.play()
            }
        @unknown default:
            break
        }
    }

    /// item 装载失败（CDN 拒绝 / 网络断 / 格式问题）：显式暴露错误，而不是让 UI 停在"假播放"
    private func handleItemStatus(_ item: AVPlayerItem) {
        guard item === loadedItem else { return }
        switch item.status {
        case .failed:
            itemStatusObservation = nil
            loadedItem = nil
            wantsToPlay = false
            player.replaceCurrentItem(with: nil)
            isLoadingStream = false
            errorText = item.error?.localizedDescription ?? "音频加载失败"
            syncPlayState()
            updateNowPlayingInfo()
        case .readyToPlay, .unknown:
            break
        @unknown default:
            break
        }
    }

    /// 只设类别/模式，不在此激活：激活会打断其他 app 正在放的音乐，应尽量晚（真正要出声时）再做
    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            print("[Player] audio session error:", error.localizedDescription)
        }
    }

    private func activateAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("[Player] activate session error:", error.localizedDescription)
        }
    }

    // MARK: 对外播放入口：点击曲目，附所在列表作为队列
    func play(_ track: Track, in list: [Track]) {
        guard track.isPlayable else { return }
        queue = list
        if let idx = list.firstIndex(where: { $0.id == track.id }) {
            queue = Array(list[idx...])
        }
        history = []
        loadAndPlay(track)
    }

    func togglePlayPause() {
        // 取流进行中不响应：此时 player 里仍是上一首的 item，操作它会造成状态错位
        guard !isLoadingStream else { return }
        // 上次取流失败（有 currentTrack 但无 item）：点播放 = 重试取流
        if player.currentItem == nil {
            if let track = currentTrack { loadAndPlay(track) }
            return
        }
        wantsToPlay = !isPlaying
        if isPlaying {
            player.pause()
        } else {
            activateAudioSession()
            player.play()
        }
        syncPlayState()
        updateNowPlayingInfo()
    }

    /// 下一首。queue.first 即当前曲目：把它挪进历史，再播新的队首
    func playNext(auto: Bool = false) {
        guard queue.count > 1 else {
            if auto { stop() }
            return
        }
        let finished = queue.removeFirst()
        appendHistory(finished)
        if let next = queue.first {
            loadAndPlay(next)
        }
    }

    /// 上一首：播放超过 3 秒先回到开头（行业惯例）；否则回退到历史里的上一首
    func playPrevious() {
        if currentTime > 3, player.currentItem != nil {
            seek(to: 0)
            return
        }
        guard let previous = history.popLast() else {
            // 没有历史可退：重播当前
            if let cur = currentTrack { loadAndPlay(cur) }
            return
        }
        // 回退 = 把上一首插回队首；刚在听的这首顺位变成「下一首」，再按下一首能回来
        queue.insert(previous, at: 0)
        loadAndPlay(previous)
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        isLoadingStream = false
        wantsToPlay = false
        itemStatusObservation = nil
        loadedItem = nil
        history = []
        player.replaceCurrentItem(with: nil)
        player.pause()
        currentTrack = nil
        currentTime = 0
        duration = 0
        syncPlayState()
        updateNowPlayingInfo()
    }

    private func appendHistory(_ track: Track) {
        history.append(track)
        if history.count > Self.historyLimit {
            history.removeFirst(history.count - Self.historyLimit)
        }
    }

    // MARK: 核心：取流并播放
    private func loadAndPlay(_ track: Track) {
        // 取消上一次尚未完成的取流：快速连点/切歌时，旧响应不得覆盖新曲目
        loadTask?.cancel()
        loadTask = nil

        currentTrack = track
        isLoadingStream = true
        errorText = nil
        currentTime = 0
        duration = Double(track.durationMs) / 1000

        loadTask = Task {
            do {
                let url = try await streamResolver.streamURL(track: track, level: AudioQuality.current.rawValue)
                // 等待期间已被更新的 play/next 取代：丢弃本次结果，不动 player
                guard !Task.isCancelled else { return }
                // 换 item：撤掉旧 item 的状态观察，改为观察新 item（装载失败会走 handleItemStatus）
                itemStatusObservation = nil
                let item = AVPlayerItem(url: url)
                itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
                    Task { @MainActor in self?.handleItemStatus(observed) }
                }
                player.replaceCurrentItem(with: item)
                loadedItem = item
                wantsToPlay = true
                activateAudioSession()
                player.play()
                isLoadingStream = false
                syncPlayState()
                updateNowPlayingInfo()
            } catch {
                guard !Task.isCancelled else { return }
                // 取流失败：清掉旧 item，避免"点播放 → 上一首复活"；togglePlayPause 会走重试路径
                itemStatusObservation = nil
                loadedItem = nil
                wantsToPlay = false
                player.replaceCurrentItem(with: nil)
                isLoadingStream = false
                errorText = error.localizedDescription
                syncPlayState()
                updateNowPlayingInfo()
            }
            loadTask = nil
        }
    }

    // MARK: 音质切换
    /// 切换音质并立即对当前曲目生效：重取流，从切换时进度继续播放。
    /// 只组合现有能力（AudioQuality.setCurrent + loadAndPlay + seek），不新增状态机逻辑；
    /// qualityReloadTask 只在等待取流落定的窗口内存活，切歌/停止都会让它自然退出。
    func applyQuality(_ quality: AudioQuality) {
        guard AudioQuality.current != quality else { return }
        AudioQuality.setCurrent(quality)
        // 正在取流时进度已被清零且旧 item 事件仍在过渡，此时重取会错位，忽略本次切换
        guard let track = currentTrack, !isLoadingStream else { return }
        let resume = currentTime
        qualityReloadTask?.cancel()
        loadAndPlay(track)
        qualityReloadTask = Task { @MainActor [weak self] in
            // 等待取流落定（成功装载或失败清场都会把 isLoadingStream 置回 false），上限 10 秒
            var waited = 0.0
            while let self, self.isLoadingStream, waited < 10 {
                do { try await Task.sleep(nanoseconds: 100_000_000) }
                catch { return } // 被取消：已有新的切换/播放接管，本次回跳作废
                waited += 0.1
            }
            guard !Task.isCancelled, let self, self.currentTrack?.id == track.id else { return }
            // 只有真正出声（装载成功）才回跳进度；取流失败时 seek 只会污染显示
            guard self.isPlaying, resume > 0.5 else { return }
            self.seek(to: min(resume, self.duration > 0 ? self.duration : resume))
        }
    }

    // MARK: 进度
    private func addPeriodicTimeObserver() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 10),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                // 只认已装载的 item：换曲期间 player 里可能还是旧 item，别把它的进度写到新曲目上
                guard let self, let item = self.player.currentItem, item === self.loadedItem else { return }
                self.currentTime = time.seconds
                if item.duration.isNumeric, item.duration.seconds > 0 {
                    self.duration = item.duration.seconds
                }
            }
        }
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 100))
        currentTime = seconds
        // 锁屏进度条是按 (elapsed, rate) 外推的，拖动后必须重写一次否则停在旧位置
        updateNowPlayingInfo()
    }

    // MARK: 锁屏 Now Playing
    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            // 没有在播曲目：整条撤掉，比留一个 rate=0 的空壳更干净
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistsText,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let cover = track.coverUrl {
            if let artwork = artworkCache[cover] {
                info[MPMediaItemPropertyArtwork] = artwork
            } else if let url = URL(string: cover) {
                fetchArtwork(from: url, forKey: cover)
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// 封面异步拉取：回来后只在本曲仍是当前曲目时写回，避免快切时把上一首的封面贴到下一首上
    private func fetchArtwork(from url: URL, forKey key: String) {
        guard artworkCache[key] == nil, !artworkInFlight.contains(key) else { return }
        artworkInFlight.insert(key)
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let artwork = data.flatMap { UIImage(data: $0) }.map { image in
                MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                // 无论成败都先清 inFlight，失败的封面下次才有机会重试
                self.artworkInFlight.remove(key)
                guard let artwork else { return }
                if self.artworkCache.count > 200 { self.artworkCache.removeAll() }
                self.artworkCache[key] = artwork
                guard self.currentTrack?.coverUrl == key else { return }
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }.resume()
    }

    // MARK: 线控（耳机/锁屏按钮）
    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in
            Task { @MainActor in
                if self.currentTrack != nil, !self.isPlaying { self.togglePlayPause() }
            }
            return .success
        }
        center.pauseCommand.addTarget { _ in
            Task { @MainActor in
                if self.isPlaying { self.togglePlayPause() }
            }
            return .success
        }
        center.nextTrackCommand.addTarget { _ in
            Task { @MainActor in self.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { _ in
            Task { @MainActor in self.playPrevious() }
            return .success
        }
    }
}
