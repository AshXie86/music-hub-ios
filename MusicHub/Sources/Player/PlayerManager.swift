import AVFoundation
import MediaPlayer

// MARK: - 播放内核：队列管理 + AVPlayer + 锁屏控制
@MainActor
final class PlayerManager: ObservableObject {
    static let shared = PlayerManager()

    @Published var currentTrack: Track?
    @Published var queue: [Track] = []
    @Published var isPlaying = false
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

    private init() {
        configureAudioSession()
        setupRemoteCommands()
        addPeriodicTimeObserver()

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.playNext(auto: true) }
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
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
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
        player.removeAllItems()
        player.pause()
        isPlaying = false
        currentTrack = nil
        currentTime = 0
        duration = 0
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
        isPlaying = false

        loadTask = Task {
            do {
                let url = try await APIClient.shared.streamURL(track: track)
                // 等待期间已被更新的 play/next 取代：丢弃本次结果，不动 player
                guard !Task.isCancelled else { return }
                let item = AVPlayerItem(url: url)
                player.removeAllItems()
                player.replaceCurrentItem(with: item)
                player.play()
                isPlaying = true
                isLoadingStream = false
                updateNowPlayingInfo()
            } catch {
                guard !Task.isCancelled else { return }
                // 取流失败：清掉旧 item，避免"点播放 → 上一首复活"；togglePlayPause 会走重试路径
                player.removeAllItems()
                isLoadingStream = false
                errorText = error.localizedDescription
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
                guard let self, let item = self.player.currentItem else { return }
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
