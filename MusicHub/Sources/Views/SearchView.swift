import SwiftUI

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
