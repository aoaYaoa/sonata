import SwiftUI

/// 全部榜单页，对应 `frontend/lib/presentation/discover/all_leaderboards_screen.dart`。
struct AllLeaderboardsScreen: View {
    let source: String

    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    @State private var items: [LeaderboardItem] = []
    @State private var didLoad = false
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var covers: [String: [String]] = [:]

    private let columns = [
        GridItem(.adaptive(minimum: 150), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            if loading {
                LoadingBlock(height: 300)
            } else if items.isEmpty {
                EmptyState(
                    systemImage: "chart.bar",
                    title: "暂无榜单",
                    hint: errorMessage ?? "换个音源试试"
                )
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(items) { item in
                        NavigationLink {
                            LeaderboardDetailScreen(item: item, source: source)
                        } label: {
                            LeaderboardCardView(
                                item: itemWithCovers(item),
                                source: source
                            )
                        }
                        .buttonStyle(.plain)
                        .task { await loadCovers(for: item) }
                    }
                }
                .padding(16)
            }
        }
        .sonataHideScrollIndicators()
        .background(theme.bg.ignoresSafeArea())
        .navigationTitle("全部榜单")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if !didLoad { await load() }
        }
    }

    private func itemWithCovers(_ item: LeaderboardItem) -> LeaderboardItem {
        var copy = item
        if copy.coverUrls.isEmpty, let fetched = covers[item.id] {
            copy.coverUrls = fetched
        }
        return copy
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await env.repository.fetchLeaderboardList(source: source)
            guard !Task.isCancelled else { return }
            items = result
            errorMessage = nil
            didLoad = true
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    private func loadCovers(for item: LeaderboardItem) async {
        guard item.coverUrls.isEmpty, covers[item.id] == nil else { return }
        guard let fetched = try? await env.repository.fetchLeaderboardCovers(
            id: item.id,
            source: source
        ), !fetched.isEmpty else { return }
        covers[item.id] = fetched
    }
}
