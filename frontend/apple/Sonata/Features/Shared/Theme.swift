import SwiftUI

/// 把设计令牌映射成随明暗模式自动切换的语义色。
/// 对应 `frontend/lib/app/theme.dart` 的 `solaraTheme`。
struct SonataTheme {
    let isDark: Bool

    var bg: Color { isDark ? DesignTokens.darkBg : DesignTokens.lightBg }
    var surfaceLow: Color { isDark ? DesignTokens.darkSurfaceLow : DesignTokens.lightSurfaceLow }
    var surface: Color { isDark ? DesignTokens.darkSurface : DesignTokens.lightSurface }
    var surfaceHigh: Color { isDark ? DesignTokens.darkSurfaceHigh : DesignTokens.lightSurfaceHigh }
    var surfaceHighest: Color { isDark ? DesignTokens.darkSurfaceHighest : DesignTokens.lightSurfaceHighest }
    var onSurface: Color { isDark ? DesignTokens.darkOnSurface : DesignTokens.lightOnSurface }
    var onSurfaceVariant: Color { isDark ? DesignTokens.darkOnSurfaceVariant : DesignTokens.lightOnSurfaceVariant }
    var outline: Color { isDark ? DesignTokens.darkOutline : DesignTokens.lightOutline }
    var outlineVariant: Color { isDark ? DesignTokens.darkOutlineVariant : DesignTokens.lightOutlineVariant }

    static var current: SonataTheme {
        #if os(macOS)
        let dark = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return SonataTheme(isDark: dark)
        #else
        return SonataTheme(isDark: UITraitCollection.current.userInterfaceStyle == .dark)
        #endif
    }
}

extension View {
    /// 卡片容器：圆角 + 背景 + 细描边，对应 `SolaraRadius.card`。
    func sonataCard(_ theme: SonataTheme, radius: CGFloat = DesignTokens.Radius.card) -> some View {
        self
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(theme.outlineVariant, lineWidth: 1)
            )
    }
}

#if os(macOS)
private let NSApp: NSApplication? = NSApplication.shared
#endif
