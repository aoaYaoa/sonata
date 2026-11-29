import SwiftUI

/// 播放队列面板，对应 `frontend/lib/presentation/queue/queue_panel.dart`。
struct QueuePanel: View {
    var followsArtwork = false
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }
    @Environment(\.dismiss) private var dismiss

    @State private var showClearConfirm = false
    @State private var actionTarget: SongActionTarget?
    @State private var mvTarget: MvTarget?

    var body: some View {
        VStack(spacing: 0) {
            header

            if playback.queue.isEmpty {
                EmptyState(
                    systemImage: "text.badge.plus",
                    title: "队列是空的",
                    hint: "在任意歌曲上长按，选「加入队列」"
                )
                Spacer(minLength: 0)
            } else {
                List {
                    ForEach(Array(playback.queue.enumerated()), id: \.element.id) { index, entry in
                        QueueRow(
                            song: entry.song,
                            isCurrent: index == playback.currentIndex,
                            isPlaying: index == playback.currentIndex && playback.snapshot.isPlaying,
                            onTap: { playback.play(at: index) },
                            onActions: { actionTarget = .standard(entry.song) }
                        )
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                playback.remove(at: IndexSet(integer: index))
                            } label: {
                                Label("移除", systemImage: "trash")
                            }
                        }
                    }
                    .onMove { source, destination in
                        playback.move(from: source, to: destination)
                    }
                    .onDelete { playback.remove(at: $0) }
                }
                .listStyle(.plain)
                .sonataHideListBackground()
            }
        }
        .background {
            if followsArtwork {
                (playback.currentArtworkColor ?? Color(hex: 0x888196))
                    .opacity(0.24).background(Color(hex: 0x1A1928)).ignoresSafeArea()
            } else {
                theme.bg.ignoresSafeArea()
            }
        }
        .preferredColorScheme(followsArtwork ? .dark : nil)
        .sheet(item: $actionTarget) { target in
            SongActionSheet(
                song: target.song,
                onPlayNow: {
                    if let index = playback.queue.firstIndex(where: { $0.song.identity == target.song.identity }) {
                        playback.play(at: index)
                    }
                },
                onToggleFavorite: { library.toggleFavorite(target.song) },
                onPlayNext: { playback.playNext(target.song) },
                onAddToQueue: { playback.append(target.song) },
                onAddToPlaylist: { addToFirstPlaylist(target.song) },
                onPlayMV: { mvTarget = MvTarget(song: target.song) },
                isFavorite: library.isFavorite(target.song),
                followsArtwork: followsArtwork
            )
        }
        .sonataMvPlayer($mvTarget)
        .alert("清空播放队列", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { playback.clearQueue() }
        } message: {
            Text("只清空列表，当前播放的歌会继续播放。")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("播放队列")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(theme.onSurface)
                Text("\(playback.queue.count) 首 · \(playback.mode.label)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Button {
                playback.mode = playback.mode.next
            } label: {
                Image(systemName: playback.mode.symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(DesignTokens.brand)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)

            Button {
                showClearConfirm = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 14))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .disabled(playback.queue.isEmpty)

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func addToFirstPlaylist(_ song: Song) {
        if library.playlists.isEmpty {
            _ = library.createPlaylist(name: "我的歌单")
        }
        guard let first = library.playlists.first else { return }
        library.add(song, toPlaylist: first.id)
    }
}

struct QueueRow: View {
    let song: Song
    let isCurrent: Bool
    let isPlaying: Bool
    var onTap: () -> Void
    var onActions: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        HStack(spacing: 10) {
            if isCurrent {
                Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(DesignTokens.brand)
                    .frame(width: 16)
            } else {
                Color.clear.frame(width: 16)
            }
            SongRow(
                song: song,
                isPlaying: isCurrent && isPlaying,
                onTap: onTap,
                actions: onActions
            )
        }
    }
}

/// 歌单详情，对应 `frontend/lib/presentation/playlist/playlist_screen.dart`。
struct PlaylistDetailScreen: View {
    let playlistID: String

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackStore
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }
    @Environment(\.dismiss) private var dismiss

    @State private var actionTarget: SongActionTarget?
    @State private var renaming = false
    @State private var draftName = ""

    private var playlist: LibraryStore.Playlist? { library.playlist(id: playlistID) }

    var body: some View {
        ScrollView {
            if let playlist {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(playlist.name)
                            .font(.system(size: 22, weight: .heavy))
                            .tracking(-0.6)
                            .foregroundStyle(theme.onSurface)
                        Text("\(playlist.songs.count) 首 · 创建于 \(playlist.createdAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.onSurfaceVariant)
                    }

                    HStack(spacing: 10) {
                        if !playlist.songs.isEmpty {
                            Button {
                                playback.play(songs: playlist.songs, startAt: 0)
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
                        Button {
                            draftName = playlist.name
                            renaming = true
                        } label: {
                            Label("重命名", systemImage: "pencil")
                                .font(.system(size: 12.5))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .background(theme.surfaceHigh)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.onSurface)
                    }

                    if playlist.songs.isEmpty {
                        EmptyState(systemImage: "music.note.list", title: "歌单还是空的")
                    } else {
                        ForEach(Array(playlist.songs.enumerated()), id: \.element.identity) { index, song in
                            SongRow(
                                song: song,
                                isPlaying: playback.snapshot.song?.identity == song.identity,
                                onTap: { playback.play(songs: playlist.songs, startAt: index) },
                                actions: {
                                    actionTarget = .removable(song, label: "从歌单移除") {
                                        library.remove(song, fromPlaylist: playlistID)
                                    }
                                }
                            )
                        }
                    }
                }
                .padding(16)
            } else {
                EmptyState(systemImage: "exclamationmark.circle", title: "歌单不存在")
            }
        }
        .sonataHideScrollIndicators()
        .background(theme.bg.ignoresSafeArea())
        .navigationTitle(playlist?.name ?? "歌单")
        #if os(iOS)
        .navigationBarHidden(false)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(item: $actionTarget) { target in
            SongActionSheet(
                song: target.song,
                onPlayNow: {
                    guard let list = playlist?.songs,
                          let index = list.firstIndex(where: { $0.identity == target.song.identity }) else { return }
                    playback.play(songs: list, startAt: index)
                },
                onToggleFavorite: { library.toggleFavorite(target.song) },
                onPlayNext: { playback.playNext(target.song) },
                onAddToQueue: { playback.append(target.song) },
                onRemove: removalAction(target),
                removeLabel: "从歌单移除",
                isFavorite: library.isFavorite(target.song)
            )
        }
        .alert("重命名歌单", isPresented: $renaming) {
            TextField("名称", text: $draftName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { library.renamePlaylist(id: playlistID, to: name) }
            }
        }
    }

    private func removalAction(_ target: SongActionTarget) -> (() -> Void)? {
        switch target {
        case .standard:
            return nil
        case .removable(_, _, let remove):
            return remove
        }
    }
}
