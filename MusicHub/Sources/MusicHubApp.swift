import SwiftUI

@main
struct MusicHubApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("主页", systemImage: "house.fill") }
                LibraryView()
                    .tabItem { Label("我的", systemImage: "heart.text.square.fill") }
                SearchView()
                    .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            }
            // iOS 26 原生 API：Apple Music 式迷你条，与 Liquid Glass 底栏融为一体
            .tabViewBottomAccessory {
                MiniPlayerBar()
            }
            .background(PlayerSheetHost())
        }
    }
}

/// 全屏播放页的宿主：只有它观察 PlayerManager 的 showFullPlayer。
/// 若在 App 根节点 @ObservedObject 整个 player，每 0.5s 一次的进度回调都会重绘整棵 TabView。
private struct PlayerSheetHost: View {
    @ObservedObject private var player = PlayerManager.shared

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .sheet(isPresented: $player.showFullPlayer) {
                FullPlayerView()
            }
    }
}
