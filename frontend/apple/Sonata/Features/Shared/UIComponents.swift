import SwiftUI

/// 共享 UI 组件，对应 `frontend/lib/presentation/widgets/solara_ui.dart`。

// MARK: - 分区标题

struct SectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(theme.onSurface)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct PageSummaryHeader: View {
    let icon: String
    let title: String
    let subtitle: String

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                LinearGradient(
                    colors: DesignTokens.sunset,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 20, weight: .heavy))
                    .tracking(-0.5)
                    .foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.onSurfaceVariant)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 10)
        .padding(.bottom, 14)
    }
}

// MARK: - 毛玻璃底板

struct GlassSurface<Content: View>: View {
    var blur: CGFloat = 24
    var tint: Color?
    var radius: CGFloat = 0
    @ViewBuilder var content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content()
            .background {
                ZStack {
                    if colorScheme == .dark {
                        DesignTokens.darkSurface.opacity(0.72)
                    } else {
                        Color.white.opacity(0.78)
                    }
                    if let tint { tint.opacity(0.5) }
                }
            }
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - 小标签

struct MiniTag: View {
    let text: String
    var color: Color = Color.black.opacity(0.42)
    var textColor: Color = .white
    var systemImage: String?

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 9, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.2)
        }
        .foregroundStyle(textColor)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

// MARK: - 音源胶囊

struct SourcePill: View {
    let label: String
    var elevated = false
    var onTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        Button(action: onTap) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.onSurface)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(theme.surfaceHigh)
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(theme.outlineVariant, lineWidth: 1)
                )
                .shadow(
                    color: elevated ? Color.black.opacity(0.12) : .clear,
                    radius: elevated ? 8 : 0,
                    y: elevated ? 3 : 0
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 空状态

struct EmptyState: View {
    var systemImage: String
    var title: String
    var hint: String?

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(theme.onSurfaceVariant.opacity(0.75))
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.onSurface)
            if let hint {
                Text(hint)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }
}

// MARK: - 加载 / 错误占位

struct LoadingBlock: View {
    var height: CGFloat = 220

    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .frame(height: height)
    }
}

// MARK: - 气氛光斑

struct AmbientGlow: View {
    var height: CGFloat = 320

    var body: some View {
        LinearGradient(
            colors: [
                DesignTokens.brand.opacity(0.20),
                DesignTokens.violet.opacity(0.12),
                .clear,
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .blur(radius: 40)
        .allowsHitTesting(false)
    }
}

// MARK: - 自动换行的标签流

/// 搜索历史这类不定宽标签的排布。SwiftUI 在 iOS 15 / macOS 12 没有 Flow layout，
/// 这里用「量好可用宽度再按行切分」的朴素实现：容器宽度通过 preference 回传，
/// 内容按估算宽度逐行填充，宽度未知时先当作单行。
struct HistoryChipFlow<Item: Hashable, Chip: View>: View {
    let items: [Item]
    let chip: (Item) -> Chip
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    @State private var availableWidth: CGFloat = 0

    init(
        items: [Item],
        spacing: CGFloat = 8,
        lineSpacing: CGFloat = 8,
        @ViewBuilder chip: @escaping (Item) -> Chip
    ) {
        self.items = items
        self.spacing = spacing
        self.lineSpacing = lineSpacing
        self.chip = chip
    }

    private var rows: [[Item]] {
        let limit = availableWidth > 1 ? availableWidth : .greatestFiniteMagnitude
        var result: [[Item]] = []
        var current: [Item] = []
        var used: CGFloat = 0
        for item in items {
            let estimate = Self.estimatedWidth(item)
            if used + estimate > limit, !current.isEmpty {
                result.append(current)
                current = []
                used = 0
            }
            current.append(item)
            used += estimate + spacing
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: lineSpacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: spacing) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, item in
                        chip(item)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: ChipFlowWidthKey.self, value: proxy.size.width)
            }
        )
        .onPreferenceChange(ChipFlowWidthKey.self) { width in
            availableWidth = width
        }
    }

    /// 中文字符按 12.5pt、ASCII 按 7.5pt 估宽，再加左右内边距与删除按钮。
    private static func estimatedWidth(_ item: Item) -> CGFloat {
        var width: CGFloat = 0
        for scalar in String(describing: item).unicodeScalars {
            width += scalar.isASCII ? 7.5 : 12.5
        }
        return width + 34
    }
}

private struct ChipFlowWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - 音源选择

struct SourceSheet: View {
    let current: String
    let onClose: () -> Void
    let onSelected: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 46
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }
    private var minimumRowHeight: CGFloat { max(44, rowHeight) }
    private var panelHeight: CGFloat { 86 + CGFloat(MusicSource.allCases.count) * minimumRowHeight }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("选择音源")
                    .font(.headline)
                    .padding(.leading, 12)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.onSurfaceVariant)
                        .frame(width: 30, height: 30)
                        .background(theme.surfaceHigh, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(MusicSource.allCases) { source in
                        sourceRow(source)
                    }
                }
            }
            .sonataHideScrollIndicators()
        }
        .foregroundStyle(theme.onSurface)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.surfaceLow.ignoresSafeArea())
        #if os(macOS)
        .frame(width: 340, height: panelHeight)
        #else
        .sonataSheetHeight(panelHeight)
        #endif
    }

    private func sourceRow(_ source: MusicSource) -> some View {
        let selected = source.rawValue == current
        return Button { onSelected(source.rawValue) } label: {
            HStack(spacing: 8) {
                Text(source.full)
                    .font(.body.weight(selected ? .semibold : .regular))
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(DesignTokens.brand.opacity(0.22), in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: minimumRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(SourceRowStyle(selected: selected, theme: theme))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SourceRowStyle: ButtonStyle {
    let selected: Bool
    let theme: SonataTheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: DesignTokens.Radius.tile)
                    .fill(configuration.isPressed ? theme.surfaceHigh : (selected ? DesignTokens.brand.opacity(0.14) : .clear))
            }
    }
}

struct SourceSheetModifier: ViewModifier {
    @Binding var isPresented: Bool
    let current: String
    let onSelected: (String) -> Void
    @State private var pendingSelection: String?

    init(isPresented: Binding<Bool>, current: String, onSelected: @escaping (String) -> Void) {
        _isPresented = isPresented
        self.current = current
        self.onSelected = onSelected
    }

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: applySelection) {
            SourceSheet(current: current, onClose: { isPresented = false }) { selection in
                guard isPresented else { return }
                pendingSelection = selection
                isPresented = false
            }
        }
    }

    private func applySelection() {
        guard let pendingSelection else { return }
        self.pendingSelection = nil
        if pendingSelection != current { onSelected(pendingSelection) }
    }
}
