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

    private let container: ModelContainer

    private init() {
        do {
            container = try ModelContainer(for: FavoriteEntry.self)
        } catch {
            fatalError("FavoriteEntry container failed: \(error)")
        }
        refreshKeys()
    }

    private func newContext() -> ModelContext {
        let ctx = ModelContext(container)
        ctx.autosaveEnabled = false
        return ctx
    }

    func refreshKeys() {
        let ctx = newContext()
        let entries = (try? ctx.fetch(FetchDescriptor<FavoriteEntry>())) ?? []
        keys = Set(entries.map(\.trackKey))
    }

    func isFavorite(_ track: Track) -> Bool {
        keys.contains(track.id)
    }

    func toggle(_ track: Track) {
        let ctx = newContext()
        let key = track.id
        if keys.contains(key) {
            let desc = FetchDescriptor<FavoriteEntry>(
                predicate: #Predicate { $0.trackKey == key }
            )
            if let entry = try? ctx.fetch(desc).first {
                try? ctx.delete(entry)
            }
            try? ctx.save()
            keys.remove(key)
        } else {
            ctx.insert(FavoriteEntry(from: track))
            try? ctx.save()
            keys.insert(key)
        }
    }

    func allEntries() -> [FavoriteEntry] {
        let ctx = newContext()
        let desc = FetchDescriptor<FavoriteEntry>(
            sortBy: [SortDescriptor(\.addedAt, order: .reverse)]
        )
        return (try? ctx.fetch(desc)) ?? []
    }
}
