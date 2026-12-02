import Foundation

// MARK: - 服务端统一包络
struct APIEnvelope<T: Decodable>: Decodable {
    let code: Int
    let data: T?
    let message: String?
}

// MARK: - 来源平台
/// v1 仅网易云。接入新平台时在这里加 case，编译器会在所有 switch 处提醒补齐分发逻辑
enum TrackSource: String, Codable {
    case netease
}

// MARK: - 统一曲目模型（与服务端契约一致）
struct Track: Identifiable, Decodable {
    var id: String { "\(source.rawValue)-\(trackId)" }
    let source: TrackSource
    let trackId: String
    let title: String
    let artists: [String]
    let album: String
    let durationMs: Int
    let isVip: Bool
    let isPlayable: Bool
    let coverUrl: String?

    var artistsText: String { artists.joined(separator: " / ") }
    var durationText: String {
        let s = durationMs / 1000
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct PlaylistSummary: Identifiable, Decodable {
    var id: String { "\(source.rawValue)-\(playlistId)" }
    let source: TrackSource
    let playlistId: String
    let name: String
    let trackCount: Int
    let coverUrl: String?
}

// MARK: - 服务端状态
struct ServerStatus: Decodable {
    let name: String
    let version: String
    let tokenRequired: Bool
    let providers: [String]
    let uptimeSec: Int
}

struct AccountInfo: Decodable {
    let loggedIn: Bool
    let userId: Int?
    let nickname: String?
    let avatarUrl: String?
    let vipType: Int
}

struct TrackPage: Decodable {
    let page: Int
    let tracks: [Track]
}

// MARK: - 歌词（服务端已归一化，两字段必有）
struct Lyrics: Decodable {
    let synced: String
    let translation: String
}
