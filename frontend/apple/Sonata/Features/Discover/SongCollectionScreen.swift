import SwiftUI

/// 分页歌曲列表页骨架，供「榜单详情」「歌单详情」共用。
/// 对应 `leaderboard_detail_screen.dart` 与 `song_list_detail_screen.dart`。
struct SongCollectionScreen: View {
    let title: String
    let subtitle: String
    let coverURLs: [String]
    let brandCoverURL: String?
    let source: String
    let loader: (Int) async throws -> [Song]

    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    @State private var songs: [Song] = []
    @State private var page = 1
    @State private var hasMore = true
    @State private var loading = true
    @State private var loadingMore = false
    @State private var didLoad = false
    @State private var errorMessage: String?
    @State private var actionTarget: SongActionTarget?
    @State private var mvTarget: MvTarget?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if loading {
                    LoadingBlock(height: 200)
                } else if let errorMessage {
                    EmptyState(
                        systemImage: "exclamationmark.triangle",
                        title: "加载失败",
                        hint: errorMessage
                    )
                } else if songs.isEmpty {
                    EmptyState(systemImage: "music.note.list", title: "暂无歌曲")
                } else {
                    ForEach(Array(songs.enumerated()), id: \.element.identity) { index, song in
                        SongRow(
                            song: song,
                            isPlaying: playback.snapshot.song?.identity == song.identity,
                            subtitle: "\(index + 1) · \(song.artist)",
                            onTap: { playback.play(songs: songs, startAt: index) },
                            actions: { actionTarget = .standard(song) }
                        )
                        .padding(.horizontal, 16)
                        .onAppear {
                            if index >= songs.count - 3 { loadMore() }
                        }
                    }
                    if loadingMore {
                        ProgressView().padding(.vertical, 14)
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .sonataHideScrollIndicators()
        .background(theme.bg.ignoresSafeArea())
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarHidden(false)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if !didLoad { await reload() }
        }
        .refreshable { await reload() }
        .sonataMvPlayer($mvTarget)
        .sheet(item: $actionTarget) { target in
            SongActionSheet(
                song: target.song,
                onPlayNow: {
                    if let index = songs.firstIndex(where: { $0.identity == target.song.identity }) {
                        playback.play(songs: songs, startAt: index)
                    }
                },
                onToggleFavorite: { library.toggleFavorite(target.song) },
                onPlayNext: { playback.playNext(target.song) },
                onAddToQueue: { playback.append(target.song) },
                onAddToPlaylist: { addToFirstPlaylist(target.song) },
                onPlayMV: { mvTarget = MvTarget(song: target.song) },
                isFavorite: library.isFavorite(target.song)
            )
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                cover
                LinearGradient(
                    colors: [.clear, Color(hex: 0xF2000000)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(14)
            }
            .frame(height: 200)
            .clipped()

            HStack(spacing: 10) {
                Text("\(songs.count) 首")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                Spacer(minLength: 0)
                if !songs.isEmpty {
                    Button {
                        playback.play(songs: songs, startAt: 0)
                    } label: {
                        Label("全部播放", systemImage: "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(DesignTokens.brand)
                            .foregroundStyle(DesignTokens.onAccent(DesignTokens.brand))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var cover: some View {
        let urls = coverURLs.compactMap { URL(string: $0) }
        if urls.count >= 4 {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    RemoteImageView(url: urls[0]); RemoteImageView(url: urls[1])
                }
                HStack(spacing: 0) {
                    RemoteImageView(url: urls[2]); RemoteImageView(url: urls[3])
                }
            }
        } else if let first = urls.first {
            RemoteImageView(url: first)
        } else if let brandCoverURL, let url = URL(string: brandCoverURL) {
            RemoteImageView(url: url)
        } else {
            LinearGradient(
                colors: DesignTokens.dusk,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        errorMessage = nil
        do {
            let result = try await loader(1)
            guard !Task.isCancelled else { return }
            songs = result
            page = 1
            hasMore = result.count >= 30
            didLoad = true
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    private func loadMore() {
        guard hasMore, !loadingMore, !loading else { return }
        loadingMore = true
        let next = page + 1
        Task {
            do {
                let result = try await loader(next)
                songs.append(contentsOf: result)
                page = next
                hasMore = result.count >= 30
            } catch {
                // 加载更多失败不打扰用户，等下一次滚动重试。
            }
            loadingMore = false
        }
    }

    private func addToFirstPlaylist(_ song: Song) {
        if library.playlists.isEmpty {
            _ = library.createPlaylist(name: "我的歌单")
        }
        guard let first = library.playlists.first else { return }
        library.add(song, toPlaylist: first.id)
    }
}

/// 榜单详情。
struct LeaderboardDetailScreen: View {
    let item: LeaderboardItem
    let source: String
    @EnvironmentObject private var env: AppEnvironment

    @State private var covers: [String] = []

    var body: some View {
        SongCollectionScreen(
            title: item.name,
            subtitle: item.updateFrequency ?? MusicSource.fullLabel(source),
            coverURLs: covers.isEmpty ? item.coverUrls : covers,
            brandCoverURL: item.coverUrl,
            source: source
        ) { page in
            try await env.discover.leaderboardDetail(id: item.id, source: source, page: page)
        }
        .task {
            if item.coverUrls.isEmpty, covers.isEmpty,
               let fetched = try? await env.repository.fetchLeaderboardCovers(id: item.id, source: source) {
                covers = fetched
            }
        }
    }
}

/// 歌单详情。
struct SongListDetailScreen: View {
    let item: SongListItem
    let source: String
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        SongCollectionScreen(
            title: item.name,
            subtitle: [item.author, item.description]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: " · "),
            coverURLs: item.coverUrls,
            brandCoverURL: item.coverUrl,
            source: source
        ) { page in
            try await env.discover.songListDetail(id: item.id, source: source, page: page)
        }
    }
}
