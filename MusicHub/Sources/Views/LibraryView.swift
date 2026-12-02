import SwiftUI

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
                    // 未登录时 playlists() 返回空数组而不是报错，原来会永远停在「加载中…」
                    if account?.loggedIn == false {
                        Text("未登录网易云").foregroundStyle(.secondary).font(.callout)
                    } else if playlists.isEmpty {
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
