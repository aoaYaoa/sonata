import SwiftUI
import AVKit

/// MV 播放页，对应 `frontend/lib/presentation/now_playing/mv_player_screen.dart`。
///
/// Flutter 端在进入时暂停音乐、退出时恢复播放；这里沿用同样的交接约定，
/// 并且只用 AVKit 的跨平台子集（iOS 15 / macOS 12 都能用）。
struct MvPlayerScreen: View {
    let mvId: String
    let source: String
    let songName: String
    let artist: String

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var playback: PlaybackStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var player: AVPlayer?
    @State private var loading = true
    @State private var errorMessage: String?
    /// 进入时音乐是否在播，用于退出后恢复。
    @State private var resumeAfterDismiss = false

    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else if loading {
                VStack(spacing: 14) {
                    ProgressView().tint(.white)
                    Text("正在获取 MV…")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "film")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.white.opacity(0.5))
                    Text(errorMessage ?? "这个音源没有可播放的 MV")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                    Button("重试") { Task { await load() } }
                        .buttonStyle(.bordered)
                        .tint(.white)
                }
                .padding(32)
            }

            // 顶栏：返回 + 歌名。视频全屏时控件由 AVKit 提供。
            VStack {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(.black.opacity(0.42))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(songName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(artist.isEmpty ? "MV" : artist)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                Spacer(minLength: 0)
            }
        }
        .task { await load() }
        .onAppear {
            // 与 Flutter 一致：进 MV 前把音乐停住，退出后恢复。
            resumeAfterDismiss = playback.snapshot.isPlaying
            if resumeAfterDismiss { playback.pause() }
        }
        .onDisappear {
            player?.pause()
            player = nil
            if resumeAfterDismiss {
                playback.togglePlayPause()
                resumeAfterDismiss = false
            }
        }
    }

    private func load() async {
        loading = true
        errorMessage = nil
        do {
            let raw = try await env.repository.fetchMvUrl(mvId: mvId, source: source)
            // 与前端的代理判定一致：B站/YouTube 的视频直链必须走后端代理，
            // 否则缺 Referer 会被源站拒绝。
            let finalURL = MvProxyPolicy.needsProxy(url: raw)
                ? "\(AppConfig.baseUrl)/proxy?url=\(Self.encode(raw))"
                : raw
            guard let url = URL(string: finalURL) else {
                throw InvalidResponseError(detail: "MV 地址无效")
            }
            let item = AVPlayerItem(url: url)
            let player = AVPlayer(playerItem: item)
            self.player = player
            loading = false
            player.play()
        } catch {
            loading = false
            errorMessage = error.localizedDescription
        }
    }

    /// 与 Dart 的 `Uri.encodeComponent` 对齐：保留 unreserved 字符集。
    static func encode(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
            ?? raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
            ?? raw
    }
}

/// MV 直链的代理判定，逐条照抄 `mv_player_screen.dart` 里的域名表。
enum MvProxyPolicy {
    private static let proxiedHosts = [
        "googlevideo.com", "bilivideo", "bilibili.com",
        "akamaized.net", "mcdn.bilivideo",
    ]

    static func needsProxy(url: String) -> Bool {
        guard url.hasPrefix("http") else { return false }
        return proxiedHosts.contains { url.contains($0) }
    }
}
