import SwiftUI

/// 首页 / 搜索，对应 `frontend/lib/presentation/search/search_panel.dart`。
///
/// 版式对齐 Flutter 端：顶部渐变气氛区放问候语，往下是「最近播放」两列小卡
/// 与「音乐馆」两列封面网格；搜索结果以浮层形式压在内容之上，不跳页。
struct HomeScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var search: SearchModel
    @EnvironmentObject private var discover: DiscoverModel

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    @State private var keyword = ""
    @State private var showSourceSheet = false
    @State private var actionTarget: SongActionTarget?
    @State private var mvTarget: MvTarget?
    @FocusState private var searchFocused: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    private var overlayVisible: Bool { search.searched }

    var body: some View {
        ZStack(alignment: .top) {
            background
            VStack(spacing: 0) {
                searchBar
                ZStack(alignment: .top) {
                    content
                        .accessibilityHidden(overlayVisible)

                    if overlayVisible {
                        GeometryReader { viewport in
                            ZStack(alignment: .top) {
                                Color.black.opacity(colorScheme == .dark ? 0.32 : 0.15)
                                    .onTapGesture(perform: dismissSearch)
                                    .accessibilityHidden(true)
                                resultsOverlay(maxHeight: viewport.size.height * 0.5)
                                    .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .clipped()
            }
        }
        .task(id: settings.searchSource) { await refreshSource() }
        .sheet(item: $actionTarget) { target in
            actionSheet(for: target)
        }
        .sonataMvPlayer($mvTarget)
        .modifier(SourceSheetModifier(isPresented: $showSourceSheet, current: settings.searchSource) {
            settings.searchSource = $0
        })
    }

    // MARK: - 背景与滚动内容

    private var background: some View {
        ZStack(alignment: .top) {
            theme.bg.ignoresSafeArea()
            AmbientGlow(height: 380)
                .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                greeting
                if !search.history.isEmpty {
                    historyChips
                }
                if !library.history.isEmpty {
                    recentlyPlayed
                }
                SectionHeader(title: "音乐馆", subtitle: "各平台实时榜单") {
                    NavigationLink {
                        AllLeaderboardsScreen(source: settings.searchSource)
                    } label: {
                        Text("全部")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DesignTokens.brand)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, -20)

                leaderboardGrid
                Spacer(minLength: 24)
            }
            .padding(.top, 12)
            .padding(.horizontal, 16)
        }
        .sonataHideScrollIndicators()
        .refreshable { await discover.loadLeaderboards(source: settings.searchSource, force: true) }
    }

    private var greeting: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let text: String
        switch hour {
        case 0..<6: text = "夜深了"
        case 6..<11: text = "早上好"
        case 11..<14: text = "中午好"
        case 14..<18: text = "下午好"
        default: text = "晚上好"
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.system(size: 26, weight: .heavy))
                .tracking(-0.8)
                .foregroundStyle(theme.onSurface)
            Text("今天想听点什么？")
                .font(.system(size: 13))
                .foregroundStyle(theme.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 16)
    }

    /// 「最近搜索」chips，对应 `frontend/lib/presentation/search/search_panel.dart`
    /// 的 `_HistoryChips`：标题右侧一键清空，每个词带独立删除按钮。
    private var historyChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("最近搜索")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.onSurfaceVariant)
                Spacer(minLength: 0)
                Button { search.clearHistory() } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.onSurfaceVariant.opacity(0.7))
                }
                .buttonStyle(.plain)
            }

            HistoryChipFlow(items: search.history) { item in
                historyChip(item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 14)
    }

    private func historyChip(_ item: String) -> some View {
        HStack(spacing: 5) {
            Text(item)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.onSurface.opacity(0.86))
                .onTapGesture {
                    keyword = item
                    search.search(keyword: item, source: settings.searchSource)
                    searchFocused = false
                }
            Button { search.removeHistory(item) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.onSurfaceVariant.opacity(0.8))
                    .padding(2)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .background(theme.surfaceHigh)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var recentlyPlayed: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近播放")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.onSurface)
                Spacer()
                NavigationLink(destination: playbackHistory) {
                    Text("更多")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DesignTokens.brand)
                }
                .buttonStyle(.plain)
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(library.history.prefix(6)) { song in
                    recentSongCard(song)
                }
            }
        }
        .padding(.bottom, 8)
    }

    private func recentSongCard(_ song: Song) -> some View {
        let isCurrent = playback.snapshot.song?.identity == song.identity
        let shape = RoundedRectangle(cornerRadius: DesignTokens.Radius.tile, style: .continuous)
        return Button {
            playNow(song, within: library.history)
        } label: {
            HStack(spacing: 10) {
                RemoteImageView(song: song)
                    .frame(width: 52, height: 52)
                    .clipped()
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isCurrent ? DesignTokens.brand : theme.onSurface)
                        .lineLimit(1)
                    Text(song.artist)
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 8)
            }
            .background(theme.surfaceHigh)
            .clipShape(shape)
            .overlay(shape.strokeBorder(isCurrent ? DesignTokens.brand.opacity(0.55) : .clear))
        }
        .buttonStyle(.plain)
    }

    private var playbackHistory: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(library.history) { song in
                    SongRow(
                        song: song,
                        isPlaying: playback.snapshot.song?.identity == song.identity,
                        onTap: { playNow(song, within: library.history) },
                        actions: { actionTarget = .standard(song) }
                    )
                }
            }
            .padding(.horizontal, 16)
        }
        .navigationTitle("播放历史")
        .background(theme.bg)
    }

    @ViewBuilder
    private var leaderboardGrid: some View {
        if discover.source != settings.searchSource || (discover.loadingLeaderboards && discover.leaderboards.isEmpty) {
            LoadingBlock(height: 220)
        } else if discover.leaderboards.isEmpty {
            EmptyState(
                systemImage: "chart.bar",
                title: "暂无榜单",
                hint: discover.leaderboardError ?? "换个音源试试"
            )
        } else {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(discover.leaderboards.prefix(12)) { item in
                    NavigationLink {
                        LeaderboardDetailScreen(item: item, source: discover.source)
                    } label: {
                        LeaderboardCardView(item: item, source: discover.source)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 搜索栏

    private var searchBar: some View {
        HStack(spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.onSurfaceVariant)
                TextField("搜索歌曲、歌手、专辑", text: $keyword)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { runSearch() }
                    .accessibilityIdentifier("home.search")
                if search.state == .loading {
                    ProgressView().controlSize(.small)
                } else if !keyword.isEmpty {
                    Button {
                        keyword = ""
                        search.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(theme.surfaceHigh)
            .clipShape(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.tile, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.tile, style: .continuous)
                    .strokeBorder(theme.outlineVariant, lineWidth: 1)
            )

            SourcePill(label: MusicSource.shortLabel(settings.searchSource), elevated: true) {
                searchFocused = false
                showSourceSheet = true
            }
            .accessibilityIdentifier("home.source")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    private func resultsOverlay(maxHeight: CGFloat) -> some View {
        let hasRows = !search.results.isEmpty && (search.state == .loaded || search.state == .loading)
        let contentHeight = hasRows ? CGFloat(search.results.count) * 58 + 12 : 164

        return VStack(spacing: 0) {
            HStack {
                Text("搜索结果")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button(action: dismissSearch) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 26, height: 26)
                        .background(theme.surfaceHigh, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭搜索结果")
            }
            .padding(.leading, 14)
            .padding(.trailing, 5)
            Divider().overlay(theme.outlineVariant)
            searchResultsList
        }
        .frame(height: min(maxHeight, contentHeight + 45))
        .background(theme.surfaceLow)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.10), radius: 12, y: 5)
    }

    private var searchResultsList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                switch search.state {
                case .failed(let message):
                    EmptyState(systemImage: "exclamationmark.triangle", title: "搜索失败", hint: message)
                case .loading where search.results.isEmpty:
                    LoadingBlock(height: 146)
                case .idle:
                    EmptyState(systemImage: "magnifyingglass", title: "输入关键词开始搜索")
                default:
                    if search.results.isEmpty {
                        EmptyState(systemImage: "music.note.list", title: "没有找到", hint: "换个关键词或音源试试")
                    } else {
                        ForEach(search.results) { song in
                            SongRow(
                                song: song,
                                isPlaying: playback.snapshot.song?.identity == song.identity,
                                onTap: { playNow(song, within: search.results) },
                                actions: { actionTarget = .standard(song) }
                            )
                            .overlay(alignment: .bottomLeading) {
                                if song.identity != search.results.last?.identity {
                                    Rectangle()
                                        .fill(theme.outlineVariant)
                                        .frame(height: 1)
                                        .padding(.leading, 58)
                                        .allowsHitTesting(false)
                                }
                            }
                            .onAppear {
                                if song.identity == search.results.last?.identity {
                                    search.loadMoreIfNeeded(currentSong: song)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .sonataHideScrollIndicators()
    }

    // MARK: - 行为

    private func dismissSearch() {
        search.clear()
        keyword = ""
        searchFocused = false
    }

    private func runSearch() {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        search.search(keyword: trimmed, source: settings.searchSource)
        searchFocused = false
    }

    private func refreshSource() async {
        let source = settings.searchSource
        if search.source != source, search.searched {
            search.search(keyword: search.keyword, source: source)
        }
        await discover.loadLeaderboards(source: source)
    }

    private func playNow(_ song: Song, within list: [Song]) {
        let index = list.firstIndex(where: { $0.identity == song.identity }) ?? 0
        playback.play(songs: list, startAt: index)
    }

    private func actionSheet(for target: SongActionTarget) -> some View {
        SongActionSheet(
            song: target.song,
            onPlayNow: { playNow(target.song, within: overlayVisible ? search.results : library.history) },
            onToggleFavorite: { library.toggleFavorite(target.song) },
            onPlayNext: { playback.playNext(target.song) },
            onAddToQueue: { playback.append(target.song) },
            onAddToPlaylist: { addToPlaylist(target.song) },
            onPlayMV: { mvTarget = MvTarget(song: target.song) },
            onRemove: removalAction(for: target),
            isFavorite: library.isFavorite(target.song)
        )
    }

    private func removalAction(for target: SongActionTarget) -> (() -> Void)? {
        switch target {
        case .standard:
            return nil
        case .removable(_, _, let remove):
            return remove
        }
    }

    private func addToPlaylist(_ song: Song) {
        if library.playlists.isEmpty {
            _ = library.createPlaylist(name: "我的歌单")
        }
        guard let first = library.playlists.first else { return }
        if library.playlist(id: first.id) == nil { return }
        library.add(song, toPlaylist: first.id)
    }
}
