import SwiftUI

/// 榜单卡片，对应 `frontend/lib/presentation/widgets/leaderboard_card.dart`。
///
/// 有 `coverUrls` 时铺 2x2 拼图，没有则退回榜单封面，再没有则渐变底色。
struct LeaderboardCardView: View {
    let item: LeaderboardItem
    let source: String

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    private var urls: [URL] {
        item.coverUrls.prefix(4).compactMap { string in
            guard !string.isEmpty else { return nil }
            return URL(string: string)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                cover
                LinearGradient(
                    colors: [.clear, Color(hex: 0xE6000000)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 4) {
                    MiniTag(
                        text: MusicSource.shortLabel(source),
                        color: DesignTokens.brand.opacity(0.9)
                    )
                    Text(item.name)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                .padding(10)
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
            )

            if let meta = item.updateFrequency, !meta.isEmpty {
                Text(meta)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var cover: some View {
        if urls.count >= 4 {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    tile(urls[0]); tile(urls[1])
                }
                HStack(spacing: 0) {
                    tile(urls[2]); tile(urls[3])
                }
            }
        } else if let first = urls.first {
            RemoteImageView(url: first)
        } else if let brand = item.coverUrl, let url = URL(string: brand) {
            RemoteImageView(url: url)
        } else {
            LinearGradient(
                colors: DesignTokens.dusk,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay(
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.white.opacity(0.7))
            )
        }
    }

    private func tile(_ url: URL) -> some View {
        RemoteImageView(url: url)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
