import SwiftUI

/// 歌曲行，对应 `frontend/lib/presentation/widgets/song_row.dart`。
struct SongRow: View {
    let song: Song
    let isPlaying: Bool
    var subtitle: String?
    var onTap: () -> Void
    var actions: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme

    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                ZStack {
                    RemoteImageView(song: song)
                        .frame(width: 46, height: 46)
                    if isPlaying {
                        PlayingIndicator()
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.name.isEmpty ? "未知歌曲" : song.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isPlaying ? DesignTokens.brand : theme.onSurface)
                        .lineLimit(1)
                    Text(subtitle ?? defaultSubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .lineLimit(1)
                }
                    Spacer(minLength: 8)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let actions {
                Button(action: actions) {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(song.name)的更多操作")
            }
        }
    }

    private var defaultSubtitle: String {
        [song.artist, song.album].filter { !$0.isEmpty }.joined(separator: " · ")
    }

}

/// 当前播放的三段跳动条，对应 `playing_indicator.dart`。
struct PlayingIndicator: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3) { index in
                Capsule()
                    .fill(DesignTokens.brand)
                    .frame(width: 3, height: barHeight(index))
            }
        }
        .padding(4)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onAppear {
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
        .accessibilityLabel("正在播放")
    }

    private func barHeight(_ index: Int) -> CGFloat {
        let base: [CGFloat] = [8, 14, 10]
        return base[index] + (phase > 0.5 ? 3 : 0)
    }
}
