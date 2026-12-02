import Foundation

// MARK: - 音质档位
/// 客户端可选音质，rawValue 与服务端 /track/:id/stream?level= 的取值一一对应。
/// 五档均已在服务端实测可用（2026-12-02：上游确认 level 逐档生效、文件体积递增、非试听）。
enum AudioQuality: String, CaseIterable, Identifiable {
    case standard   // 标准 128k
    case higher     // 较高 192k
    case exhigh     // 极高 320k
    case lossless   // 无损 FLAC
    case hires      // Hi-Res

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "标准"
        case .higher:   return "较高"
        case .exhigh:   return "极高"
        case .lossless: return "无损"
        case .hires:    return "Hi-Res"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "128kbps MP3"
        case .higher:   return "192kbps MP3"
        case .exhigh:   return "320kbps MP3"
        case .lossless: return "FLAC 无损"
        case .hires:    return "FLAC Hi-Res"
        }
    }

    /// 当前生效档位（持久化在 UserDefaults，key = player.quality；默认 exhigh 与历史行为一致）
    static var current: AudioQuality {
        AudioQuality(rawValue: UserDefaults.standard.string(forKey: "player.quality") ?? "") ?? .exhigh
    }

    static func setCurrent(_ quality: AudioQuality) {
        UserDefaults.standard.set(quality.rawValue, forKey: "player.quality")
    }
}
