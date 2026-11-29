import SwiftUI

/// 我的页，对应 `frontend/lib/presentation/my/my_screen.dart`。
///
/// 入口：我的收藏 / 我的歌单（新建、全部播放、删除）/ 播放队列 / 本地音乐 / 播放历史。
struct MyScreen: View {
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    @State private var newPlaylistName = ""
    @State private var showCreateDialog = false
    @State private var pendingDelete: LibraryStore.Playlist?
    @State private var actionTarget: SongActionTarget?
    @State private var mvTarget: MvTarget?
    @State private var showQueue = false
    @State private var toast: String?
    @State private var exportDocument: SongListDocument?
    @State private var exporting = false
    @State private var importingSongs = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header

                entrySection("我的收藏", count: library.favorites.count) {
                    SongCollectionList(
                        songs: library.favorites,
                        emptyHint: "还没有收藏的歌曲",
                        onSelect: { song, all in
                            playback.play(songs: all, startAt: all.firstIndex { $0.identity == song.identity } ?? 0)
                        },
                        onActions: { song in actionTarget = .standard(song) }
                    )
                }

                playlistSection

                entrySection("播放历史", count: library.history.count) {
                    SongCollectionList(
                        songs: library.history,
                        emptyHint: "还没有播放记录",
                        onSelect: { song, all in
                            playback.play(songs: all, startAt: all.firstIndex { $0.identity == song.identity } ?? 0)
                        },
                        onActions: { song in actionTarget = .standard(song) }
                    )
                }

                entrySection("本地音乐", count: library.localSongs.count) {
                    LocalSongsSection(
                        songs: library.localSongs,
                        onSelect: { song in
                            playback.play(songs: library.localSongs,
                                           startAt: library.localSongs.firstIndex { $0.identity == song.identity } ?? 0)
                        }
                    )
                }

                quickActions
                Spacer(minLength: 24)
            }
        }
        .sonataHideScrollIndicators()
        .background(theme.bg.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(theme.surfaceHighest)
                    .clipShape(Capsule())
                    .padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        #if os(iOS)
        .navigationBarHidden(true)
        #endif
        .sheet(item: $actionTarget) { target in
            SongActionSheet(
                song: target.song,
                onPlayNow: {
                    playback.play(songs: [target.song], startAt: 0)
                },
                onToggleFavorite: { library.toggleFavorite(target.song) },
                onPlayNext: { playback.playNext(target.song) },
                onAddToQueue: { playback.append(target.song) },
                onAddToPlaylist: { addToFirstPlaylist(target.song) },
                onPlayMV: { mvTarget = MvTarget(song: target.song) },
                onDownload: { download(target.song) },
                isFavorite: library.isFavorite(target.song)
            )
        }
        .sonataMvPlayer($mvTarget)
        .sheet(isPresented: $showQueue) {
            QueuePanel()
                .environmentObject(playback)
        }
        .alert("新建歌单", isPresented: $showCreateDialog) {
            TextField("歌单名称", text: $newPlaylistName)
            Button("取消", role: .cancel) { newPlaylistName = "" }
            Button("创建") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { _ = library.createPlaylist(name: name) }
                newPlaylistName = ""
            }
        }
        .alert(
            "删除歌单",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )
        ) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let playlist = pendingDelete { library.deletePlaylist(id: playlist.id) }
                pendingDelete = nil
            }
        } message: {
            Text("「\(pendingDelete?.name ?? "")」将被删除，此操作不可撤销。")
        }
    }

    private var header: some View {
        PageSummaryHeader(
            icon: "music.note",
            title: "音乐库",
            subtitle: "\(library.favorites.count) 收藏 · \(library.playlists.count) 歌单 · \(library.history.count) 播放记录"
        )
        .padding(.horizontal, 16)
    }

    private var quickActions: some View {
        let columns = [GridItem(.flexible(minimum: 0), spacing: 10), GridItem(.flexible(minimum: 0))]
        return LazyVGrid(columns: columns, spacing: 8) {
            LibraryActionButton(title: "播放队列（\(playback.queue.count)）", icon: "list.bullet") {
                showQueue = true
            }

            LibraryActionButton(title: "清空历史", icon: "trash") {
                library.clearHistory()
            }
            .disabled(library.history.isEmpty)

            LibraryActionButton(title: "导出收藏", icon: "square.and.arrow.up") {
                do {
                    exportDocument = try SongListDocument(songs: library.favorites)
                    exporting = true
                } catch {
                    showToast("导出失败：\(error.localizedDescription)")
                }
            }
            .disabled(library.favorites.isEmpty)

            LibraryActionButton(title: "导入列表", icon: "square.and.arrow.down.on.square") {
                importingSongs = true
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: TransferService.exportFileName()
        ) { result in
            switch result {
            case .success(let url):
                showToast("已导出到 \(url.lastPathComponent)")
            case .failure(let error):
                showToast("导出失败：\(error.localizedDescription)")
            }
        }
        .fileImporter(
            isPresented: $importingSongs,
            allowedContentTypes: TransferService.songListType,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let songs = try TransferService.readSongs(from: url)
                    guard !songs.isEmpty else {
                        showToast("列表里没有歌曲")
                        return
                    }
                    // 导入的列表进「我的收藏」，与 Flutter 端的列表导入落点一致。
                    songs.filter { !library.isFavorite($0) }.forEach { library.toggleFavorite($0) }
                    showToast("已导入 \(songs.count) 首")
                } catch {
                    showToast("导入失败：\(error.localizedDescription)")
                }
            case .failure(let error):
                showToast("导入失败：\(error.localizedDescription)")
            }
        }
    }

    private func download(_ song: Song) {
        Task {
            do {
                if let url = try await TransferService.download(
                    song: song,
                    quality: settings.playbackQuality,
                    repository: env.repository
                ) {
                    showToast("已保存到 \(url.lastPathComponent)")
                }
            } catch {
                showToast("下载失败：\(error.localizedDescription)")
            }
        }
    }

    private func showToast(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            await MainActor.run { toast = nil }
        }
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("我的歌单")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.onSurface)
                Text("\(library.playlists.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                Spacer(minLength: 8)
                Button {
                    showCreateDialog = true
                } label: {
                    Label("新建", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DesignTokens.brand)
                }
                .buttonStyle(.plain)
            }

            if library.playlists.isEmpty {
                Text("点右上角「新建」开始整理你的收藏")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .padding(.vertical, 12)
            } else {
                ForEach(library.playlists) { playlist in
                    NavigationLink {
                        PlaylistDetailScreen(playlistID: playlist.id)
                    } label: {
                        HStack(spacing: 11) {
                            ZStack {
                                LinearGradient(
                                    colors: DesignTokens.dusk,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                Image(systemName: "music.note.list")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(theme.onSurface)
                                    .lineLimit(1)
                                Text("\(playlist.songs.count) 首")
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.onSurfaceVariant)
                            }
                            Spacer(minLength: 0)

                            Button {
                                pendingDelete = playlist
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 13))
                                    .foregroundStyle(theme.onSurfaceVariant)
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("全部播放") {
                            playback.play(songs: playlist.songs, startAt: 0)
                        }
                        Button("删除歌单", role: .destructive) { pendingDelete = playlist }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func entrySection<Content: View>(
        _ title: String,
        count: Int,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.onSurface)
                Text("\(count)")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func addToFirstPlaylist(_ song: Song) {
        if library.playlists.isEmpty {
            _ = library.createPlaylist(name: "我的歌单")
        }
        guard let first = library.playlists.first else { return }
        library.add(song, toPlaylist: first.id)
    }
}

/// 固定高度可滚动的歌曲列表片段，用于「我的」页各分区。
struct SongCollectionList: View {
    let songs: [Song]
    let emptyHint: String
    let onSelect: (Song, [Song]) -> Void
    let onActions: (Song) -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        if songs.isEmpty {
            Text(emptyHint)
                .font(.system(size: 12))
                .foregroundStyle(theme.onSurfaceVariant)
                .padding(.vertical, 10)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(songs.prefix(8).enumerated()), id: \.element.identity) { _, song in
                    SongRow(
                        song: song,
                        isPlaying: false,
                        onTap: { onSelect(song, songs) },
                        actions: { onActions(song) }
                    )
                }
                if songs.count > 8 {
                    Text("还有 \(songs.count - 8) 首")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
            }
        }
    }
}

/// 本地音乐分区：支持文件选择导入与删除。
struct LocalSongsSection: View {
    let songs: [Song]
    let onSelect: (Song) -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }
    @EnvironmentObject private var library: LibraryStore
    @State private var importing = false
    @State private var importError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if songs.isEmpty {
                Text("还没有本地歌曲，点「导入」添加")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .padding(.vertical, 8)
            } else {
                ForEach(songs) { song in
                    SongRow(
                        song: song,
                        isPlaying: false,
                        subtitle: "本地文件",
                        onTap: { onSelect(song) },
                        actions: nil
                    )
                    .contextMenu {
                        Button("从资料库移除", role: .destructive) {
                            LocalFileAccess.delete(song)
                            library.removeLocalSong(song)
                        }
                    }
                }
            }

            LibraryActionButton(title: "导入本地文件", icon: "square.and.arrow.down") {
                importing = true
            }

            if let importError {
                Text(importError)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: LocalFileAccess.audioTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                var added: [Song] = []
                for url in urls {
                    if let song = LocalFileAccess.importFile(at: url) {
                        added.append(song)
                    }
                }
                if added.isEmpty {
                    importError = "没有可导入的音频文件"
                } else {
                    library.addLocalSongs(added)
                    importError = nil
                }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
    }
}

private struct LibraryActionButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 12.5, weight: .medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(theme.surfaceHigh, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.tile))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.onSurface)
    }
}
