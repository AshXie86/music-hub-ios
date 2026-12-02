import SwiftUI
import SwiftData

// MARK: - 本地收藏（SwiftData 持久化，与平台解耦）
@Model
final class FavoriteEntry {
    @Attribute(.unique) var trackKey: String
    var source: String
    var trackId: String
    var title: String
    var artistsText: String
    /// 艺人数组（新字段）。老记录为空数组，此时 toTrack() 退回按 artistsText 拆分。
    /// 只增不改，是为了让既有 SwiftData 存储走轻量迁移而不是打不开
    var artists: [String] = []
    var album: String
    var durationMs: Int
    var isVip: Bool
    var isPlayable: Bool
    var coverUrl: String?
    var addedAt: Date

    init(from track: Track) {
        self.trackKey = track.id
        self.source = track.source.rawValue
        self.trackId = track.trackId
        self.title = track.title
        self.artistsText = track.artistsText
        self.artists = track.artists
        self.album = track.album
        self.durationMs = track.durationMs
        self.isVip = track.isVip
        self.isPlayable = track.isPlayable
        self.coverUrl = track.coverUrl
        self.addedAt = Date()
    }

    func toTrack() -> Track {
        Track(
            // 老记录 source 一定是 netease（v1 只有这一个来源）
            source: TrackSource(rawValue: source) ?? .netease,
            trackId: trackId,
            title: title,
            artists: artists.isEmpty ? artistsText.split(separator: " / ").map(String.init) : artists,
            album: album,
            durationMs: durationMs,
            isVip: isVip,
            isPlayable: isPlayable,
            coverUrl: coverUrl
        )
    }
}

// MARK: - 收藏服务：自管 ModelContainer，全局单例
@MainActor
final class FavoritesService: ObservableObject {
    static let shared = FavoritesService()

    /// 已收藏的 trackKey 集合（track.id），供行内星标判断
    @Published private(set) var keys: Set<String> = []
    /// 持久化不可用（容器打不开 / 模型迁移失败）时为 false：收藏退化为仅本次运行有效，而不是启动即崩。
    /// 侧载升级改了 @Model 字段时最容易撞上这条
    @Published private(set) var persistenceAvailable = true

    private let container: ModelContainer?
    /// 持久化不可用时的内存态收藏（重启即失）
    private var memoryEntries: [FavoriteEntry] = []

    private init() {
        do {
            container = try ModelContainer(for: FavoriteEntry.self)
        } catch {
            container = nil
            persistenceAvailable = false
            print("[Favorites] SwiftData container unavailable, favorites are in-memory only:", error.localizedDescription)
        }
        refreshKeys()
    }

    private func newContext() -> ModelContext? {
        guard let container else { return nil }
        let ctx = ModelContext(container)
        ctx.autosaveEnabled = false
        return ctx
    }

    /// 写盘统一入口：失败要留痕，否则 keys 与磁盘会悄悄分叉
    private func save(_ ctx: ModelContext) {
        do {
            try ctx.save()
        } catch {
            print("[Favorites] save failed:", error.localizedDescription)
        }
    }

    func refreshKeys() {
        keys = Set(allEntries().map(\.trackKey))
    }

    func isFavorite(_ track: Track) -> Bool {
        keys.contains(track.id)
    }

    func toggle(_ track: Track) {
        let key = track.id
        if keys.contains(key) {
            if let ctx = newContext() {
                let desc = FetchDescriptor<FavoriteEntry>(
                    predicate: #Predicate { $0.trackKey == key }
                )
                do {
                    if let entry = try ctx.fetch(desc).first {
                        ctx.delete(entry)
                        save(ctx)
                    }
                } catch {
                    print("[Favorites] delete lookup failed:", error.localizedDescription)
                }
            }
            memoryEntries.removeAll { $0.trackKey == key }
            keys.remove(key)
        } else {
            let entry = FavoriteEntry(from: track)
            if let ctx = newContext() {
                ctx.insert(entry)
                save(ctx)
            } else {
                memoryEntries.append(entry)
            }
            keys.insert(key)
        }
    }

    func allEntries() -> [FavoriteEntry] {
        guard let ctx = newContext() else {
            return memoryEntries.sorted { $0.addedAt > $1.addedAt }
        }
        let desc = FetchDescriptor<FavoriteEntry>(
            sortBy: [SortDescriptor(\.addedAt, order: .reverse)]
        )
        do {
            return try ctx.fetch(desc)
        } catch {
            print("[Favorites] fetch failed:", error.localizedDescription)
            return []
        }
    }
}
