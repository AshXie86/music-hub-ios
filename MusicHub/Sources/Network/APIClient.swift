import Foundation

// MARK: - API 错误
enum APIError: LocalizedError {
    case notConfigured
    case http(Int)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "尚未配置服务端地址或 token，请到「我的 → 设置」填写"
        case .http(let code): return "网络请求失败（HTTP \(code)）"
        case .server(let msg): return msg
        }
    }

    /// 非 200 响应：能解出服务端包络就透出它的 message（如 401 的 token 说明），否则退回 HTTP 状态码
    static func from(_ http: HTTPURLResponse, data: Data) -> APIError {
        if let envelope = try? JSONDecoder().decode(APIEnvelope<String>.self, from: data),
           let message = envelope.message, !message.isEmpty {
            return .server(message)
        }
        return .http(http.statusCode)
    }
}

// MARK: - 取流抽象
/// 播放内核只认这个协议，不知道平台数量；平台差异全部封在 APIClient.streamURL 的 switch 里
protocol StreamResolving {
    func streamURL(track: Track, level: String) async throws -> URL
}

// MARK: - 服务端 API 客户端（契约见 music-aggregator-design.md §3）
final class APIClient: StreamResolving {
    static let shared = APIClient()

    private var baseURL: String {
        (UserDefaults.standard.string(forKey: "server.baseURL") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var token: String {
        (UserDefaults.standard.string(forKey: "server.token") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        return URLSession(configuration: cfg)
    }()

    var isConfigured: Bool { !baseURL.isEmpty && !token.isEmpty }

    private func request<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        guard var comps = URLComponents(string: baseURL + path) else {
            throw APIError.notConfigured
        }
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else { throw APIError.notConfigured }

        var req = URLRequest(url: url)
        req.setValue(token, forHTTPHeaderField: "x-api-token")

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw APIError.from(http, data: data)
        }
        let envelope = try JSONDecoder().decode(APIEnvelope<T>.self, from: data)
        if envelope.code != 0 {
            throw APIError.server(envelope.message ?? "未知服务端错误 (code \(envelope.code))")
        }
        guard let payload = envelope.data else {
            throw APIError.server("服务端返回空数据")
        }
        return payload
    }

    // MARK: 端点
    func serverStatus() async throws -> ServerStatus {
        guard !baseURL.isEmpty else { throw APIError.notConfigured }
        // status 端点豁免鉴权，探活不需要 token
        guard let url = URL(string: baseURL + "/api/server/status") else { throw APIError.notConfigured }
        let (data, _) = try await session.data(from: url)
        let envelope = try JSONDecoder().decode(APIEnvelope<ServerStatus>.self, from: data)
        guard envelope.code == 0, let s = envelope.data else {
            throw APIError.server("服务端探活失败")
        }
        return s
    }

    func search(keyword: String, page: Int = 1, size: Int = 30) async throws -> [Track] {
        let page_: TrackPage = try await request("/api/netease/search", query: [
            "keyword": keyword, "page": String(page), "size": String(size),
        ])
        return page_.tracks
    }

    func account() async throws -> AccountInfo {
        try await request("/api/netease/account")
    }

    func playlists() async throws -> [PlaylistSummary] {
        try await request("/api/netease/playlists")
    }

    func playlistTracks(id: String, page: Int = 1, size: Int = 50) async throws -> [Track] {
        let p: TrackPage = try await request("/api/netease/playlist/\(id)/tracks", query: [
            "page": String(page), "size": String(size),
        ])
        return p.tracks
    }

    func recommendSongs() async throws -> [Track] {
        try await request("/api/netease/recommend/songs")
    }

    func recommendPlaylists(limit: Int = 12) async throws -> [PlaylistSummary] {
        let list: [PlaylistSummary] = try await request("/api/netease/recommend/playlists", query: ["limit": String(limit)])
        return list
    }

    /// 歌词：原文 LRC（带时间轴）+ 译文（可能为空）
    func lyrics(trackId: String) async throws -> Lyrics {
        try await request("/api/netease/track/\(trackId)/lyrics")
    }

    /// 取流：返回 302 后的真实音频 URL 交给 AVPlayer。按来源平台分发——这是客户端唯一必须知道平台的地方
    func streamURL(track: Track, level: String = "exhigh") async throws -> URL {
        let path: String
        switch track.source {
        case .netease:
            path = "/api/netease/track/\(track.trackId)/stream"
        }
        guard var comps = URLComponents(string: baseURL + path) else { throw APIError.notConfigured }
        comps.queryItems = [URLQueryItem(name: "level", value: level)]
        guard let url = comps.url else { throw APIError.notConfigured }
        var req = URLRequest(url: url)
        req.setValue(token, forHTTPHeaderField: "x-api-token")
        // 只要 302 后的最终地址，不要音频正文：CDN 支持 Range，只取 1 字节
        //（否则 URLSession 会把整首歌下完再丢掉，再让 AVPlayer 重下一遍）。服务端的错误 JSON 不受 Range 影响
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw APIError.from(http, data: data)
        }
        guard let finalURL = resp.url else { throw APIError.server("取流失败：无有效地址") }
        return finalURL
    }
}
