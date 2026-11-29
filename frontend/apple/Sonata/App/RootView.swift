import SwiftUI

/// 双端导航骨架。
/// - iPhone：底栏三标签 + 迷你播放器 + 全屏播放页。
/// - Mac：侧栏 + 右侧内容区 + 底部迷你播放条。
struct RootView: View {
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: Tab = .home
    @State private var showPlayer = false
    @State private var scrollEnabled = true
    #if os(macOS)
    @State private var visitedTabs: Set<Tab> = [.home]
    #endif

    enum Tab: String, CaseIterable, Identifiable {
        case home, discover, library, settings
        var id: String { rawValue }
        var label: String {
            switch self {
            case .home: return "首页"
            case .discover: return "发现"
            case .library: return "我的"
            case .settings: return "设置"
            }
        }
        var symbol: String {
            switch self {
            case .home: return "house"
            case .discover: return "square.grid.2x2"
            case .library: return "music.note.list"
            case .settings: return "gearshape"
            }
        }
    }

    var body: some View {
        shell
            .task {
                guard !skipBootstrap else { return }
                await env.bootstrap()
            }
    }

    private var skipBootstrap: Bool {
        ProcessInfo.processInfo.arguments.contains("-sonata-skip-bootstrap")
    }

    @ViewBuilder
    private var shell: some View {
        #if os(macOS)
        macLayout
        #else
        phoneLayout
        #endif
    }

    // MARK: - macOS
    //
    // 用 HStack 自绘侧栏，而不是 `NavigationSplitView`：后者要求 macOS 13，
    // 而 Flutter 端 `macos/Runner.xcodeproj` 的 `MACOSX_DEPLOYMENT_TARGET` 是 12.0，
    // 迁移后必须保持同一部署下限。

    #if os(macOS)
    private var macLayout: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                ZStack {
                    ForEach(Tab.allCases.filter { visitedTabs.contains($0) }) { tab in
                        content(for: tab)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .opacity(selection == tab ? 1 : 0)
                            .disabled(selection != tab)
                            .allowsHitTesting(selection == tab)
                            .accessibilityHidden(selection != tab)
                    }
                }
                if settings.debugMode {
                    DebugConsole(bus: env.logs)
                }
                MiniPlayerBar(showPlayer: $showPlayer)
            }
        }
        .sheet(isPresented: $showPlayer) {
            NowPlayingScreen()
                .sonataEnvironment(env)
                .frame(minWidth: 720, minHeight: 620)
        }
    }

    private var sidebar: some View {
        let theme = SonataTheme(isDark: colorScheme == .dark)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(
                        colors: DesignTokens.sunset,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 24, height: 24)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    )
                Text("Sonata")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.onSurface)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 14)

            ForEach(Tab.allCases) { tab in
                Button {
                    visitedTabs.insert(tab)
                    selection = tab
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 18)
                        Text(tab.label)
                            .font(.system(size: 13, weight: selection == tab ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .foregroundStyle(selection == tab ? theme.onSurface : theme.onSurfaceVariant)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(selection == tab ? theme.onSurface.opacity(0.10) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
                .accessibilityIdentifier("sidebar.\(tab.rawValue)")
            }

            Spacer(minLength: 0)
        }
        .frame(width: 200)
        .background(theme.surfaceLow)
    }
    #endif

    // MARK: - iOS

    #if os(iOS)
    private var phoneLayout: some View {
        TabView(selection: $selection) {
            ForEach(Tab.allCases) { tab in
                VStack(spacing: 0) {
                    NavigationView {
                        content(for: tab)
                    }
                    .navigationViewStyle(.stack)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                    if settings.debugMode {
                        DebugConsole(bus: env.logs)
                    }
                    MiniPlayerBar(showPlayer: $showPlayer)
                }
                .background(SonataTheme(isDark: colorScheme == .dark).bg)
                .tabItem { Label(tab.label, systemImage: tab.symbol) }
                .tag(tab)
            }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            NowPlayingScreen()
                .sonataEnvironment(env)
        }
    }
    #endif

    // MARK: - 内容

    @ViewBuilder
    private func content(for tab: Tab) -> some View {
        switch tab {
        case .home:
            HomeScreen()
        case .discover:
            DiscoverScreen()
        case .library:
            MyScreen()
        case .settings:
            SettingsScreen()
        }
    }
}
