import SwiftUI

/// 设置页，对应 `frontend/lib/presentation/settings/settings_screen.dart`。
///
/// 分区顺序与 Flutter 一致：外观 / 播放 / 睡眠定时器 / Cookie 管理 / 同步 / 存储 / 开发者 / 关于。
struct SettingsScreen: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    @State private var picker: PickerRequest?
    @State private var showSourceSheet = false
    @State private var showSleepSheet = false
    @State private var cacheCount = ImageCache.shared.count

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageSummaryHeader(
                    icon: "gearshape",
                    title: "应用偏好",
                    subtitle: "主题：\(settings.themeMode.label) · 音质：\(PlaybackQuality.label(settings.playbackQuality))"
                )

                GroupLabel("外观")
                card {
                    SettingsTile(
                        icon: "circle.lefthalf.filled",
                        iconColor: DesignTokens.violet,
                        title: "主题模式",
                        subtitle: settings.themeMode.label,
                        trailing: AnyView(themeSegment)
                    )
                }
                gap

                GroupLabel("播放")
                card {
                    SettingsTile(
                        icon: "waveform.badge.magnifyingglass",
                        iconColor: Color(hex: 0x4F8CFF),
                        title: "播放音质",
                        subtitle: PlaybackQuality.label(settings.playbackQuality)
                    ) {
                        picker = PickerRequest(
                            title: "播放音质",
                            items: PlaybackQuality.available(for: playback.snapshot.song)
                                .map { ($0, PlaybackQuality.label($0)) },
                            current: settings.playbackQuality
                        ) { quality in
                            settings.set(quality: quality)
                            playback.setQuality(quality)
                        }
                    }
                    Divider().overlay(theme.outlineVariant)
                    SettingsTile(
                        icon: "safari",
                        iconColor: Color(hex: 0xFF9A5C),
                        title: "音乐来源",
                        subtitle: MusicSource.fullLabel(settings.searchSource)
                    ) {
                        showSourceSheet = true
                    }
                }
                gap

                GroupLabel("睡眠定时器")
                card {
                    SettingsTile(
                        icon: "moon.zzz",
                        iconColor: Color(hex: 0x6C7BFF),
                        title: "定时关闭",
                        subtitle: env.sleepTimer.active
                            ? (env.sleepTimer.remainingLabel ?? "已启用")
                            : "未启用",
                        subtitleColor: env.sleepTimer.active ? DesignTokens.brand : nil,
                        trailing: env.sleepTimer.active
                            ? AnyView(
                                Button {
                                    env.sleepTimer.cancel()
                                } label: {
                                    Text("取消")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(DesignTokens.brand.opacity(0.16))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(DesignTokens.brand)
                            )
                            : nil
                    ) {
                        showSleepSheet = true
                    }
                }
                gap

                GroupLabel("Cookie 管理")
                CookieSection()
                gap

                GroupLabel("同步")
                syncSection
                gap

                GroupLabel("存储")
                card {
                    SettingsTile(
                        icon: "photo",
                        iconColor: DesignTokens.violet,
                        title: "清除封面缓存",
                        subtitle: cacheCount == 0 ? "当前没有缓存" : "当前缓存 \(cacheCount) 张封面"
                    ) {
                        ImageCache.shared.clear()
                        cacheCount = ImageCache.shared.count
                    }
                    Divider().overlay(theme.outlineVariant)
                    SettingsTile(
                        icon: "cloud",
                        iconColor: theme.onSurfaceVariant,
                        title: "后端地址",
                        subtitle: AppConfig.baseUrl
                    )
                }
                gap

                GroupLabel("开发者")
                card {
                    SettingsTile(
                        icon: "ant",
                        iconColor: Color(hex: 0xFF5F6D),
                        title: "调试模式",
                        subtitle: "在播放条下方显示日志控制台",
                        trailing: AnyView(
                            Toggle("", isOn: Binding(
                                get: { settings.debugMode },
                                set: { settings.debugMode = $0 }
                            ))
                            .labelsHidden()
                            .tint(DesignTokens.brand)
                        )
                    )
                }
                gap

                GroupLabel("关于")
                card {
                    SettingsTile(
                        icon: "info.circle",
                        iconColor: Color(hex: 0x6C7BFF),
                        title: "Sonata",
                        subtitle: appVersion
                    )
                    Divider().overlay(theme.outlineVariant)
                    SettingsTile(
                        icon: "music.note",
                        iconColor: DesignTokens.brand,
                        title: "音源",
                        subtitle: MusicSource.allCases.map { $0.short }.joined(separator: " / ")
                    )
                }

                Text("音乐，随心所至")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.onSurfaceVariant.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 28)
                    .padding(.bottom, 40)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .sonataHideScrollIndicators()
        .background(theme.bg.ignoresSafeArea())
        #if os(iOS)
        .navigationBarHidden(true)
        #endif
        .sheet(item: $picker) { request in
            PickerSheet(request: request)
        }
        .modifier(SourceSheetModifier(isPresented: $showSourceSheet, current: settings.searchSource) {
            settings.searchSource = $0
        })
        .sheet(isPresented: $showSleepSheet) {
            SleepTimerSheet()
        }
        .onAppear { cacheCount = ImageCache.shared.count }
    }

    // MARK: - 组件

    private var themeSegment: some View {
        Picker("", selection: Binding(
            get: { settings.themeMode },
            set: { settings.themeMode = $0 }
        )) {
            ForEach(SettingsStore.ThemeMode.allCases) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 190)
    }

    private var syncSection: some View {
        card {
            SettingsTile(
                icon: "arrow.triangle.2.circlepath.icloud",
                iconColor: Color(hex: 0x4FB0FF),
                title: "队列 / 收藏 / 歌单",
                subtitle: syncSubtitle,
                subtitleColor: sync.lastError != nil ? Color(hex: 0xFF5F6D) : nil,
                trailing: sync.syncing
                    ? AnyView(ProgressView().controlSize(.small))
                    : nil
            ) {
                Task { await sync.push() }
            }
        }
    }

    private var syncSubtitle: String {
        if let error = sync.lastError { return "同步失败：\(error)" }
        if sync.syncing { return "正在同步…" }
        if let last = sync.lastSyncedAt { return "上次同步 \(Self.agoLabel(last))" }
        return "尚未同步"
    }

    static func agoLabel(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "刚刚" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) 分钟前" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) 小时前" }
        return "\(hours / 24) 天前"
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        guard let version else { return "无法读取版本信息" }
        if let build, !build.isEmpty { return "版本 \(version) · 构建 \(build)" }
        return "版本 \(version)"
    }

    private var gap: some View { Color.clear.frame(height: 22) }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                    .strokeBorder(theme.outlineVariant, lineWidth: 1)
            )
    }
}

/// 分组小标签，对应 Flutter 的 `_GroupLabel`。
struct GroupLabel: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(1.1)
            .foregroundStyle(theme.onSurfaceVariant)
            .padding(.top, 18)
            .padding(.bottom, 8)
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 设置行，对应 Flutter 的 `_SettingsTile`：左侧带色底图标 + 标题 + 副标题 + 尾部。
struct SettingsTile: View {
    let icon: String
    let iconColor: Color
    let title: String
    var subtitle: String?
    var subtitleColor: Color?
    var trailing: AnyView?
    var onTap: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    init(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String? = nil,
        subtitleColor: Color? = nil,
        trailing: AnyView? = nil,
        onTap: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.subtitleColor = subtitleColor
        self.trailing = trailing
        self.onTap = onTap
    }

    var body: some View {
        let row = HStack(spacing: 13) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(iconColor.opacity(0.16))
                .frame(width: 32, height: 32)
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 15))
                        .foregroundStyle(iconColor)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(theme.onSurface)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(subtitleColor ?? theme.onSurfaceVariant)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let trailing {
                trailing
            } else if onTap != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.onSurfaceVariant.opacity(0.7))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())

        if let onTap {
            Button(action: onTap) { row }
                .buttonStyle(.plain)
        } else {
            row
        }
    }
}

/// 通用底部选择器。
struct PickerRequest: Identifiable {
    let id = UUID()
    let title: String
    let items: [(String, String)]
    let current: String
    var onSelect: (String) -> Void
}

struct PickerSheet: View {
    let request: PickerRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule()
                .fill(theme.onSurfaceVariant.opacity(0.3))
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 16)

            Text(request.title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(theme.onSurface)
                .padding(.leading, 8)
                .padding(.bottom, 8)

            ForEach(request.items, id: \.0) { key, label in
                Button {
                    request.onSelect(key)
                    dismiss()
                } label: {
                    HStack {
                        Text(label)
                            .font(.system(size: 14))
                            .foregroundStyle(theme.onSurface)
                        Spacer(minLength: 8)
                        if request.current == key {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DesignTokens.brand)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .background(
                        request.current == key
                            ? DesignTokens.brand.opacity(0.12)
                            : Color.clear
                    )
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.tile, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.surface.ignoresSafeArea())
        .sonataSheetHeight(CGFloat(120 + request.items.count * 46))
    }
}

/// 睡眠定时器选择，对应 `_showSleepTimerSheet`。
struct SleepTimerSheet: View {
    var embedded = false
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    var body: some View {
        if embedded {
            presets
        } else {
            presets
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(theme.surface.ignoresSafeArea())
                .sonataSheetHeight(240)
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !embedded {
                Text("睡眠定时器")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(theme.onSurface)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 9)], spacing: 9) {
                ForEach(SleepTimer.Preset.all) { preset in
                    Button {
                        env.sleepTimer.start(preset.duration)
                        dismiss()
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 13))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity)
                            .background(theme.surfaceHigh)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.onSurface)
                }
            }
        }
    }
}

/// Cookie 管理分区，对应 `_CookieSection`。
struct CookieSection: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }

    @State private var status: [String: CookieStatus] = [:]
    @State private var loadingType: String?
    @State private var importingType: String?
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            row(type: "youtube", icon: "play.rectangle", color: Color(hex: 0xFF5F6D), title: "YouTube Cookie")
            Divider().overlay(theme.outlineVariant)
            row(type: "bilibili", icon: "tv", color: Color(hex: 0x4FACFE), title: "B站 Cookie")
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                .strokeBorder(theme.outlineVariant, lineWidth: 1)
        )
        .task {
            if status.isEmpty { await refresh() }
        }
        .fileImporter(
            isPresented: Binding(
                get: { importingType != nil },
                set: { if !$0 { importingType = nil } }
            ),
            allowedContentTypes: [.plainText],
            allowsMultipleSelection: false
        ) { result in
            guard let type = importingType else { return }
            importingType = nil
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await upload(type: type, url: url) }
            case .failure(let error):
                failed = true
                message = error.localizedDescription
            }
        }
        .alert(message ?? "", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好", role: .cancel) { message = nil }
        }
    }

    private func row(type: String, icon: String, color: Color, title: String) -> some View {
        let current = status[type]
        return SettingsTile(
            icon: icon,
            iconColor: color,
            title: title,
            subtitle: current?.label ?? "加载中…",
            subtitleColor: statusColor(current),
            trailing: loadingType == type ? AnyView(ProgressView().controlSize(.small)) : nil
        ) {
            guard loadingType == nil else { return }
            importingType = type
        }
    }

    private func statusColor(_ status: CookieStatus?) -> Color? {
        guard let status, status.exists else { return nil }
        if status.isExpired { return Color(hex: 0xFF5F6D) }
        if let days = status.daysUntilExpiry, days <= 1 { return DesignTokens.amber }
        return DesignTokens.mint
    }

    private func refresh() async {
        do {
            status = try await env.cookies.fetchStatus()
        } catch {
            status = [:]
        }
    }

    private func upload(type: String, url: URL) async {
        loadingType = type
        defer { loadingType = nil }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let result = try await env.cookies.upload(type: type, fileURL: url)
            status[type] = result
            failed = false
            message = "上传成功"
        } catch {
            failed = true
            message = "上传失败: \(error.localizedDescription)"
        }
    }
}
