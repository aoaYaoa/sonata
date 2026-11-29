import SwiftUI

/// 常驻迷你播放条，对应 `frontend/lib/presentation/player/player_bar.dart`。
///
/// 视觉目标：像一张「悬浮的小唱片」而不是工具栏 —— 毛玻璃底 + 底部极细进度线，
/// 封面 44pt，右侧三个控制键，播放键用实心强调色。
struct MiniPlayerBar: View {
    @Binding var showPlayer: Bool

    @EnvironmentObject private var playback: PlaybackStore
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    private var snapshot: PlaybackSnapshot { playback.snapshot }

    private var progress: Double {
        guard snapshot.duration > 0 else { return 0 }
        return min(max(snapshot.position / snapshot.duration, 0), 1)
    }

    var body: some View {
        if let song = snapshot.song {
            content(song)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background {
                    ZStack {
                        if colorScheme == .dark {
                            DesignTokens.darkSurfaceHigh.opacity(0.82)
                        } else {
                            Color.white.opacity(0.86)
                        }
                    }
                    .background(.ultraThinMaterial)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(alignment: .bottom) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.onSurface.opacity(0.12))
                            Capsule()
                                .fill(DesignTokens.brand)
                                .frame(width: geo.size.width * progress)
                        }
                    }
                    .frame(height: 2)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 4)
                    .allowsHitTesting(false)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(theme.outlineVariant.opacity(0.6), lineWidth: 1)
                )
                .onTapGesture { showPlayer = true }
                .accessibilityIdentifier("miniplayer.bar")
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
        }
    }

    private func content(_ song: Song) -> some View {
        HStack(spacing: 10) {
            MiniPlayerArtwork(song: song, isPlaying: snapshot.isPlaying && !snapshot.isLoading)

            VStack(alignment: .leading, spacing: 2) {
                Text(song.name.isEmpty ? "未知歌曲" : song.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                Text(song.artist.isEmpty ? song.source : song.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Button { playback.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 15))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.onSurface)
            .disabled(playback.queue.isEmpty)

            Button { playback.togglePlayPause() } label: {
                ZStack {
                    Circle().fill(DesignTokens.brand)
                    if snapshot.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .tint(DesignTokens.onAccent(DesignTokens.brand))
                    } else {
                        Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DesignTokens.onAccent(DesignTokens.brand))
                    }
                }
                .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Button { playback.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 15))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.onSurface)
            .disabled(playback.queue.isEmpty)
        }
    }
}

private struct MiniPlayerArtwork: View {
    private static let rotationDuration: TimeInterval = 20

    let song: Song
    let isPlaying: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var elapsed: TimeInterval = 0
    @State private var startedAt: TimeInterval?

    private var shouldRotate: Bool { isPlaying && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: startedAt == nil)) { _ in
            let runningTime = startedAt.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0
            let rotationTime = (elapsed + runningTime).truncatingRemainder(dividingBy: Self.rotationDuration)
            RemoteImageView(song: song)
                .frame(width: 44, height: 44)
                .clipShape(Circle())
                .rotationEffect(.degrees(rotationTime / Self.rotationDuration * 360))
        }
        .onAppear { setRotating(shouldRotate) }
        .sonataOnChange(of: shouldRotate) { setRotating($0) }
        .onDisappear { setRotating(false) }
    }

    private func setRotating(_ rotating: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if rotating {
            if startedAt == nil { startedAt = now }
        } else if let startedAt {
            elapsed = (elapsed + now - startedAt).truncatingRemainder(dividingBy: Self.rotationDuration)
            self.startedAt = nil
        }
    }
}

/// macOS 菜单栏播放命令，对应 Flutter 端没有的桌面快捷键能力。
struct PlaybackCommands: Commands {
    @ObservedObject var store: PlaybackStore

    var body: some Commands {
        CommandMenu("播放") {
            Button(store.snapshot.isPlaying ? "暂停" : "播放") {
                store.togglePlayPause()
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(store.snapshot.song == nil)

            Button("下一首") { store.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(store.queue.isEmpty)

            Button("上一首") { store.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(store.queue.isEmpty)

            Divider()

            ForEach(PlaybackMode.allCases) { mode in
                Button {
                    store.mode = mode
                } label: {
                    Text(store.mode == mode ? "✓ \(mode.label)" : mode.label)
                }
            }
        }
    }
}
