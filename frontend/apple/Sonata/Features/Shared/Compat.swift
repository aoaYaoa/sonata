import SwiftUI

// 兼容层：iOS 15 / macOS 12 下限下，一批 SwiftUI 修饰符要到更高系统才可用。
// 这里统一收口，页面侧只调 `sonata*` 前缀的包装，避免到处撒 `#available`。

extension View {
    /// 隐藏滚动指示器。`scrollIndicators(_:)` 要求 iOS 16 / macOS 13。
    @ViewBuilder
    func sonataHideScrollIndicators() -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            scrollIndicators(.hidden)
        } else {
            self
        }
    }

    /// 把 sheet 固定成指定高度。`presentationDetents` 要求 iOS 16 / macOS 13。
    @ViewBuilder
    func sonataSheetHeight(_ height: CGFloat) -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            presentationDetents([.height(height)])
                .presentationDragIndicator(.visible)
        } else {
            self
        }
    }

    /// 把 sheet 固定成中号。`presentationDetents` 要求 iOS 16 / macOS 13。
    @ViewBuilder
    func sonataSheetMedium() -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        } else {
            self
        }
    }

    /// 去掉 List 默认背景。`scrollContentBackground(_:)` 要求 iOS 16 / macOS 13。
    @ViewBuilder
    func sonataHideListBackground() -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            scrollContentBackground(.hidden)
        } else {
            self
        }
    }
}

/// 全屏展示一个可 Identifiable 的页面。`fullScreenCover` 只在 iOS 有，
/// macOS 用 sheet 承担同样的「盖住主界面」职责。
extension View {
    @ViewBuilder
    func sonataFullScreenCover<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        #if os(iOS)
        fullScreenCover(item: item, content: content)
        #else
        sheet(item: item, content: content)
        #endif
    }
}

/// 从任意列表挂 MV 全屏页。各处 actions sheet 只需要置一个 `MvTarget?`。
extension View {
    func sonataMvPlayer(_ target: Binding<MvTarget?>) -> some View {
        modifier(MvPlayerModifier(target: target))
    }
}

private struct MvPlayerModifier: ViewModifier {
    @Binding var target: MvTarget?
    @EnvironmentObject private var env: AppEnvironment

    func body(content: Content) -> some View {
        content.sonataFullScreenCover(item: $target) { item in
            MvPlayerScreen(
                mvId: item.id,
                source: item.source,
                songName: item.name,
                artist: item.artist
            )
            .sonataEnvironment(env)
        }
    }
}

/// 旧版 `onChange` 是单参数闭包（iOS 14+/macOS 11+ 可用，iOS 17 起标记弃用）。
/// 统一走这个包装，避免每个调用点都写可用性分支。
extension View {
    func sonataOnChange<V: Equatable>(
        of value: V,
        perform action: @escaping (V) -> Void
    ) -> some View {
        onChange(of: value) { newValue in
            action(newValue)
        }
    }
}
