import SwiftUI

@main
struct MusicHubApp: App {
    @ObservedObject var player = PlayerManager.shared

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(player)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    MiniPlayerBar()
                }
                .sheet(isPresented: $player.showFullPlayer) {
                    FullPlayerView()
                }
        }
    }
}

// iOS 26 上 TabView 底栏自动获得 Liquid Glass 材质，无需显式 API
struct RootTabView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("主页", systemImage: "house.fill") }
            LibraryView()
                .tabItem { Label("我的", systemImage: "heart.text.square.fill") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
        }
    }
}
