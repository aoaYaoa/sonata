import SwiftUI

/// 歌曲长按 / 更多菜单，对应 `frontend/lib/presentation/widgets/song_actions.dart`。
///
/// 动作按「这一行能做什么」自动裁剪：本地歌曲不出现网络动作，
/// 没有 mvId 就不出现「播放 MV」。
struct SongActionSheet: View {
    let song: Song
    var onPlayNow: () -> Void
    var onToggleFavorite: () -> Void
    var onPlayNext: () -> Void
    var onAddToQueue: () -> Void
    var onAddToPlaylist: (() -> Void)?
    var onPlayMV: (() -> Void)?
    /// 下载到本地。本地歌曲与不支持的音源不显示这一项。
    var onDownload: (() -> Void)?
    var onRemove: (() -> Void)?
    var removeLabel: String = "从列表移除"
    var isFavorite: Bool
    var followsArtwork = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var playback: PlaybackStore
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        VStack(spacing: 12) {
            header
            ScrollView {
                VStack(spacing: 0) {
                row("play.fill", "立即播放") { dismiss(); onPlayNow() }
                row(isFavorite ? "heart.fill" : "heart", isFavorite ? "取消收藏" : "收藏") {
                    dismiss(); onToggleFavorite()
                }
                row("text.line.first.and.arrowtriangle.forward", "下一首播放") {
                    dismiss(); onPlayNext()
                }
                row("text.badge.plus", "加入队列") { dismiss(); onAddToQueue() }
                if let onAddToPlaylist, song.source != MusicSource.localId {
                    row("music.note.list", "添加到歌单") { dismiss(); onAddToPlaylist() }
                }
                if let onPlayMV, let mvId = song.mvId, !mvId.isEmpty {
                    row("film", "播放 MV") { dismiss(); onPlayMV() }
                }
                if let onDownload, song.source != MusicSource.localId {
                    row("arrow.down.circle", "下载") { dismiss(); onDownload() }
                }
                if let onRemove {
                    Divider().padding(.leading, 48)
                    row("minus.circle", removeLabel, danger: true) { dismiss(); onRemove() }
                }
                }
                .background(theme.onSurface.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .background {
            if followsArtwork {
                (playback.currentArtworkColor ?? Color(hex: 0x888196))
                    .opacity(0.24).background(Color(hex: 0x1A1928)).ignoresSafeArea()
            } else {
                theme.surface.ignoresSafeArea()
            }
        }
        .preferredColorScheme(followsArtwork ? .dark : nil)
        #if os(macOS)
        .frame(width: 360, height: panelHeight)
        #else
        .sonataSheetHeight(panelHeight)
        #endif
    }

    private var panelHeight: CGFloat {
        let extraRows = [onAddToPlaylist != nil && song.source != MusicSource.localId,
                         onPlayMV != nil && !(song.mvId ?? "").isEmpty,
                         onDownload != nil && song.source != MusicSource.localId,
                         onRemove != nil].filter { $0 }.count
        return 110 + CGFloat(4 + extraRows) * 46
    }

    private var header: some View {
        HStack(spacing: 12) {
            RemoteImageView(song: song)
            .frame(width: 54, height: 54)
            .clipped()
            VStack(alignment: .leading, spacing: 3) {
                Text(song.name.isEmpty ? "未知歌曲" : song.name)
                    .font(.headline)
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(2)
                Text([song.artist, song.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
    }

    private func row(
        _ symbol: String,
        _ title: String,
        danger: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 22)
                Text(title).font(.subheadline)
                Spacer(minLength: 0)
            }
            .foregroundStyle(danger ? Color.red : theme.onSurface)
            .padding(.horizontal, 10)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

enum SongActionTarget: Identifiable {
    case standard(Song)
    case removable(Song, label: String, remove: () -> Void)

    var id: String {
        switch self {
        case .standard(let s): return s.identity
        case .removable(let s, _, _): return "remove:\(s.identity)"
        }
    }

    var song: Song {
        switch self {
        case .standard(let s): return s
        case .removable(let s, _, _): return s
        }
    }
}
