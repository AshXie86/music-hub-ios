import SwiftUI

// MARK: - 主页：每日推荐 + 推荐歌单
struct HomeView: View {
    @State private var dailyTracks: [Track] = []
    @State private var playlists: [PlaylistSummary] = []
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if !APIClient.shared.isConfigured {
                        ConfigHint()
                    } else {
                        section("每日推荐") {
                            if loading && dailyTracks.isEmpty {
                                ProgressRow()
                            } else {
                                ForEach(dailyTracks) { track in
                                    TrackRow(track: track)
                                        .onTapGesture {
                                            PlayerManager.shared.play(track, in: dailyTracks)
                                        }
                                }
                            }
                        }
                        section("推荐歌单") {
                            ForEach(playlists) { pl in
                                NavigationLink {
                                    PlaylistDetailView(playlist: pl)
                                } label: {
                                    PlaylistRow(playlist: pl)
                                }
                            }
                        }
                    }
                    if let errorText {
                        ErrorBanner(text: errorText)
                    }
                }
                .padding(.horizontal)
            }
            .navigationTitle("主页")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        guard APIClient.shared.isConfigured else { return }
        loading = true
        errorText = nil
        // 两个请求各自成败：每日推荐需要登录态、失败是常态，不能连坐推荐歌单（它有匿名降级）
        async let songs = APIClient.shared.recommendSongs()
        async let pls = APIClient.shared.recommendPlaylists()
        do {
            dailyTracks = try await songs
        } catch {
            errorText = error.localizedDescription
        }
        do {
            playlists = try await pls
        } catch {
            errorText = errorText ?? error.localizedDescription
        }
        loading = false
    }

    @ViewBuilder
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold))
            content()
        }
    }
}

// MARK: - 我的：云歌单 + 收藏 + 设置入口
struct LibraryView: View {
    @State private var playlists: [PlaylistSummary] = []
    @State private var account: AccountInfo?
    @State private var errorText: String?
    @ObservedObject private var favorites = FavoritesService.shared

    var body: some View {
        NavigationStack {
            List {
                if let account {
                    Section("账号") {
                        HStack {
                            Image(systemName: "person.circle.fill").font(.largeTitle).foregroundStyle(.secondary)
                            VStack(alignment: .leading) {
                                Text(account.nickname ?? "未登录").font(.headline)
                                Text(account.vipType > 0 ? "VIP 会员" : "普通账号").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("本地收藏") {
                    NavigationLink {
                        FavoritesView()
                    } label: {
                        HStack {
                            Image(systemName: "star.fill").foregroundStyle(.yellow)
                            Text("收藏夹")
                            Spacer()
                            Text("\(favorites.keys.count) 首").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("云歌单") {
                    if playlists.isEmpty {
                        Text(errorText ?? "加载中…").foregroundStyle(.secondary).font(.callout)
                    } else {
                        ForEach(playlists) { pl in
                            NavigationLink {
                                PlaylistDetailView(playlist: pl)
                            } label: {
                                PlaylistRow(playlist: pl)
                            }
                        }
                    }
                }
                Section {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("设置", systemImage: "gearshape")
                    }
                }
            }
            .navigationTitle("我的")
            .task { await load() }
        }
    }

    private func load() async {
        guard APIClient.shared.isConfigured else { return }
        // 各自成败：歌单失败不应连坐账号信息，反之亦然
        async let pls = APIClient.shared.playlists()
        async let acc = APIClient.shared.account()
        do {
            playlists = try await pls
        } catch {
            errorText = error.localizedDescription
        }
        do {
            account = try await acc
        } catch {
            errorText = errorText ?? error.localizedDescription
        }
    }
}

// MARK: - 搜索
struct SearchView: View {
    @State private var keyword = ""
    @State private var tracks: [Track] = []
    @State private var searching = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                if let errorText {
                    ErrorBanner(text: errorText)
                }
                ForEach(tracks) { track in
                    TrackRow(track: track)
                        .onTapGesture {
                            PlayerManager.shared.play(track, in: tracks)
                        }
                }
                if searching {
                    ProgressRow()
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $keyword, prompt: "搜索歌曲 / 歌手")
            .onSubmit(of: .search) { Task { await run() } }
        }
    }

    private func run() async {
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty, APIClient.shared.isConfigured else { return }
        searching = true
        errorText = nil
        do {
            tracks = try await APIClient.shared.search(keyword: kw)
        } catch {
            errorText = error.localizedDescription
        }
        searching = false
    }
}

// MARK: - 设置
struct SettingsView: View {
    @AppStorage("server.baseURL") private var baseURL = ""
    @AppStorage("server.token") private var token = ""
    @State private var testing = false
    @State private var resultText: String?
    @State private var resultOK = false

    var body: some View {
        Form {
            Section("服务端") {
                TextField("地址，如 http://192.168.1.100:8600", text: $baseURL)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField("Token", text: $token)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            Section {
                Button {
                    Task { await test() }
                } label: {
                    if testing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("测试连接")
                    }
                }
                if let resultText {
                    Label(resultText, systemImage: resultOK ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(resultOK ? Color.green : Color.red)
                        .font(.callout)
                }
            } header: {
                Text("连接测试")
            } footer: {
                Text("服务端跑在电脑上（npm start，端口 8600），iPhone 需与电脑同一 Wi-Fi。Token 在服务端启动日志或 data/token.txt 中查看。")
            }
        }
        .navigationTitle("设置")
    }

    private func test() async {
        testing = true
        resultText = nil
        do {
            let s = try await APIClient.shared.serverStatus()
            // status 端点免鉴权：再用一次带 token 的真实请求确认 token 正确（错了会带服务端中文提示）
            let account = try await APIClient.shared.account()
            resultOK = true
            resultText = "已连接 \(s.name) v\(s.version)，可用平台：\(s.providers.joined(separator: "、"))；token 有效，网易云\(account.loggedIn ? "已登录" : "未登录")"
        } catch {
            resultOK = false
            resultText = error.localizedDescription
        }
        testing = false
    }
}

// MARK: - 通用小组件
struct ConfigHint: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "server.rack").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("先完成服务端配置").font(.headline)
            Text("到「我的 → 设置」填写服务端地址与 Token").font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

struct TrackRow: View {
    let track: Track
    @ObservedObject private var favorites = FavoritesService.shared

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if track.isVip {
                        Text("VIP").font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Color.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(.orange)
                    }
                    Text(track.title)
                        .font(.body)
                        .strikethrough(!track.isPlayable)
                        .foregroundStyle(track.isPlayable ? .primary : .secondary)
                }
                Text("\(track.artistsText) · \(track.album)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(track.durationText).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
            Button {
                favorites.toggle(track)
            } label: {
                Image(systemName: favorites.isFavorite(track) ? "star.fill" : "star")
                    .font(.body)
                    .foregroundStyle(favorites.isFavorite(track) ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.plain)
            .padding(.leading, 4)
        }
        .opacity(track.isPlayable ? 1 : 0.55)
    }
}

struct PlaylistRow: View {
    let playlist: PlaylistSummary
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list").font(.title3).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name).font(.callout).lineLimit(1)
                Text("\(playlist.trackCount) 首").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct ProgressRow: View {
    var body: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .padding(.vertical, 12)
    }
}

struct ErrorBanner: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.red)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}
