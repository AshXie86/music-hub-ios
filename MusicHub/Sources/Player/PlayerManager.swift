import AVFoundation
import MediaPlayer

// MARK: - 播放内核：队列管理 + AVPlayer + 锁屏控制
@MainActor
final class PlayerManager: ObservableObject {
    static let shared = PlayerManager()

    @Published var currentTrack: Track?
    @Published var queue: [Track] = []
    /// 播放意图：由 player.timeControlStatus 派生（.playing / .waiting 都算"在播"），不再手工维护
    @Published private(set) var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isLoadingStream = false
    @Published var showFullPlayer = false
    @Published var errorText: String?

    private let player = AVQueuePlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    /// 当前取流任务句柄：新播放/切歌时取消上一个，防止旧响应覆盖新曲目
    private var loadTask: Task<Void, Never>?
    /// 已成功装载的 item：时间回调/播完回调只认它，过滤换曲期间旧 item 的残留事件
    private var loadedItem: AVPlayerItem?
    private var timeStatusObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    /// 用户播放意图：主动播放=true，主动暂停/停止/失败=false；系统替我们暂停（来电/拔耳机）时保持不变，
    /// 用于中断结束后判断是否应恢复——不依赖"系统先暂停还是先发通知"的顺序
    private var wantsToPlay = false

    private init() {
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

        // 中断（来电 / Siri / 其他 app 抢占）：系统会替我们暂停；结束时若系统允许且之前在播则恢复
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
            player.removeAllItems()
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

    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("[Player] audio session error:", error.localizedDescription)
        }
    }

    // MARK: 对外播放入口：点击曲目，附所在列表作为队列
    func play(_ track: Track, in list: [Track]) {
        guard track.isPlayable else { return }
        queue = list
        if let idx = list.firstIndex(where: { $0.id == track.id }) {
            queue = Array(list[idx...])
        }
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
            player.play()
        }
        syncPlayState()
        updateNowPlayingInfo()
    }

    func playNext(auto: Bool = false) {
        guard queue.count > 1 else {
            if auto { stop() }
            return
        }
        queue.removeFirst()
        if let next = queue.first {
            loadAndPlay(next)
        }
    }

    func playPrevious() {
        // v1 简化：不支持回退到已播完曲目，仅重播当前
        if let cur = currentTrack {
            loadAndPlay(cur)
        }
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        isLoadingStream = false
        wantsToPlay = false
        itemStatusObservation = nil
        loadedItem = nil
        player.removeAllItems()
        player.pause()
        currentTrack = nil
        currentTime = 0
        duration = 0
        syncPlayState()
        updateNowPlayingInfo()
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
                let url = try await APIClient.shared.streamURL(track: track)
                // 等待期间已被更新的 play/next 取代：丢弃本次结果，不动 player
                guard !Task.isCancelled else { return }
                // 换 item：撤掉旧 item 的状态观察，改为观察新 item（装载失败会走 handleItemStatus）
                itemStatusObservation = nil
                let item = AVPlayerItem(url: url)
                itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
                    Task { @MainActor in self?.handleItemStatus(observed) }
                }
                player.removeAllItems()
                player.replaceCurrentItem(with: item)
                loadedItem = item
                wantsToPlay = true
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
                player.removeAllItems()
                isLoadingStream = false
                errorText = error.localizedDescription
                syncPlayState()
                updateNowPlayingInfo()
            }
            loadTask = nil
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
    }

    // MARK: 锁屏 Now Playing
    private func updateNowPlayingInfo() {
        var info: [String: Any] = [:]
        if let track = currentTrack {
            info[MPMediaItemPropertyTitle] = track.title
            info[MPMediaItemPropertyArtist] = track.artistsText
            info[MPMediaItemPropertyAlbumTitle] = track.album
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
            info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        } else {
            info[MPNowPlayingInfoPropertyPlaybackRate] = 0.0
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        if let cover = currentTrack?.coverUrl, let url = URL(string: cover) {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                if let data, let image = UIImage(data: data) {
                    let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                    DispatchQueue.main.async {
                        var i = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                        i[MPMediaItemPropertyArtwork] = artwork
                        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
                    }
                }
            }.resume()
        }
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
