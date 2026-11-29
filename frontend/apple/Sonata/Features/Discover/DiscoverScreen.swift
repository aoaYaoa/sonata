import SwiftUI

/// 发现页，对应 `frontend/lib/presentation/discover/discover_screen.dart`。
///
/// 版式：歌单标题 + 音源胶囊，往下是封面网格。曲风筛选只对网易云显示，
/// 因为只有它有这个分类维度（与 Flutter 端判定一致）。
struct DiscoverScreen: View {
    @EnvironmentObject private var discover: DiscoverModel
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    @State private var showSourceSheet = false

    private var currentSource: String { settings.searchSource }
    private var supportsGenre: Bool { currentSource == "netease" }
    private var tag: String { discover.songListSource == currentSource ? discover.songListTag : "" }

    private let columns = [
        GridItem(.adaptive(minimum: 148), spacing: 14, alignment: .topLeading)
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if discover.songListSource != currentSource || (discover.loadingSongLists && discover.songLists.isEmpty) {
                    LoadingBlock(height: 260)
                } else if discover.songLists.isEmpty {
                    EmptyState(
                        systemImage: "square.grid.2x2",
                        title: "暂无歌单",
                        hint: discover.songListError ?? "换个音源试试"
                    )
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(discover.songLists) { item in
                            NavigationLink {
                                SongListDetailScreen(item: item, source: currentSource)
                            } label: {
                                SongListCardView(item: item, source: currentSource)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                discover.loadMoreSongLists(source: currentSource, after: item.id)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    if discover.loadingMoreSongLists {
                        ProgressView().padding(.vertical, 16)
                    }
                }
                Spacer(minLength: 24)
            }
        }
        .sonataHideScrollIndicators()
        .background(theme.bg.ignoresSafeArea())
        #if os(iOS)
        .navigationBarHidden(true)
        #endif
        .task(id: currentSource) {
            await discover.loadSongLists(source: currentSource)
        }
        .refreshable { await discover.loadSongLists(source: currentSource, force: true) }
        .modifier(SourceSheetModifier(isPresented: $showSourceSheet, current: currentSource) {
            settings.searchSource = $0
        })
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("热门歌单")
                    .font(.headline)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                SourcePill(label: MusicSource.shortLabel(currentSource)) {
                    showSourceSheet = true
                }
                .accessibilityIdentifier("discover.source")
            }
            if supportsGenre {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        genreChip("全部", value: "")
                        ForEach(AppConfig.genres, id: \.self) { genre in
                            genreChip(genre, value: genre)
                        }
                    }
                }
                .sonataHideScrollIndicators()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private func genreChip(_ label: String, value: String) -> some View {
        Button {
            let source = currentSource
            Task { await discover.loadSongLists(source: source, tag: value) }
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tag == value ? DesignTokens.onAccent(DesignTokens.brand) : theme.onSurface)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(tag == value ? DesignTokens.brand : theme.surfaceHigh)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// 歌单卡片：封面 + 两行文字，与 Flutter 端「不压字」的形态一致。
struct SongListCardView: View {
    let item: SongListItem
    let source: String

    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorScheme) private var colorScheme
    @State private var coverLookup: (item: SongListItem, url: URL?)?
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }
    private var albumCover: URL? { item.coverUrls.lazy.compactMap { URL(string: $0) }.first }
    private var fetchedCover: URL? { coverLookup?.item == item ? coverLookup?.url : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            cover
                .aspectRatio(1, contentMode: .fit)
                .clipShape(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                )
            Text(item.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.onSurface)
                .lineLimit(2)
            if let count = item.playCount, count > 0 {
                Text("\(count) 次播放")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            } else if !item.author.isEmpty {
                Text(item.author)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }
        }
        .task(id: item) {
            guard source == MusicSource.tencent.rawValue, albumCover == nil, coverLookup?.item != item,
                  let covers = try? await env.repository.fetchLeaderboardCovers(id: item.id, source: source),
                  !Task.isCancelled else { return }
            coverLookup = (item, covers.lazy.compactMap { URL(string: $0) }.first)
        }
    }

    @ViewBuilder
    private var cover: some View {
        if let url = albumCover ?? fetchedCover ?? item.coverUrl.flatMap({ URL(string: $0) }) {
            RemoteImageView(url: url)
        } else {
            LinearGradient(
                colors: DesignTokens.sunset,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay(
                Image(systemName: "music.note.list")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(.white.opacity(0.75))
            )
        }
    }
}
