import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// 全屏播放页，对应 `frontend/lib/presentation/now_playing/now_playing_screen.dart`。
///
/// 两页横滑：封面页 / 歌词页；底部是进度条 + 传输控制；快捷入口
/// 音质放在歌曲信息旁，其余选项收在更多面板内。
struct NowPlayingScreen: View {
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var page = 0
    #if os(iOS)
    @GestureState private var dragPosition: TimeInterval?
    #else
    @State private var scrub: (songID: String, position: TimeInterval)?
    #endif
    @State private var optionPanel: OptionPanel?
    @State private var showQueue = false
    @State private var showAddPlaylist = false
    @State private var openPlaylistAfterOptions = false
    @State private var pendingMV: MvTarget?
    @State private var toast: String?
    @State private var mvTarget: MvTarget?

    private let white = Color.white
    private let muted = Color(hex: 0xC1BDCD)

    private var song: Song? { playback.snapshot.song }
    private var vinyl: Bool { settings.playerLayout == .vinyl }
    private var accent: Color { playback.currentArtworkColor ?? Color(hex: 0x888196) }
    private var panelBackground: some View {
        accent.opacity(0.24).background(Color(hex: 0x1A1928)).ignoresSafeArea()
    }

    private enum OptionPanel: String, Identifiable {
        case more, layout, quality, speed, volume, info, eq, sleep
        var id: String { rawValue }
        var title: String {
            switch self {
            case .more: return "播放选项"
            case .layout: return "播放页样式"
            case .quality: return "播放音质"
            case .speed: return "播放速度"
            case .volume: return "音量"
            case .info: return "歌曲信息"
            case .eq: return "音效"
            case .sleep: return "睡眠定时"
            }
        }
    }

    var body: some View {
        ZStack {
            backdrop
            GeometryReader { geo in
                let wide = geo.size.width > 620
                VStack(spacing: 0) {
                    header
                    TabView(selection: $page) {
                        coverPage.frame(maxWidth: 640).tag(0)
                        lyricPage.frame(maxWidth: 640).tag(1)
                    }
                    #if os(iOS)
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    #endif
                    dock
                }
                .frame(maxWidth: wide ? 640 : .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, wide ? 0 : 20)
            }
        }
        .background(Color(hex: 0x1A1928).ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.system(size: 12))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.6))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: Binding(
            get: { optionPanel != nil },
            set: { if !$0 { optionPanel = nil } }
        ), onDismiss: finishOptions) {
            optionsSheet
        }
        .sheet(isPresented: $showQueue) {
            QueuePanel(followsArtwork: true).sonataEnvironment(env)
        }
        .sheet(isPresented: $showAddPlaylist) {
            if let song {
                AddToPlaylistSheet(song: song, followsArtwork: true).sonataEnvironment(env)
            }
        }
        .sonataFullScreenCover(item: $mvTarget) { target in
            MvPlayerScreen(
                mvId: target.id,
                source: target.source,
                songName: target.name,
                artist: target.artist
            )
            .sonataEnvironment(env)
        }
    }

    // MARK: - 背景

    private var backdrop: some View {
        ZStack {
            Color(hex: 0x1A1928)
            accent.opacity(playback.currentArtworkColor == nil ? 0.22 : 0.72)
            LinearGradient(
                colors: [.black.opacity(0.15), .black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: vinyl ? "chevron.down" : "chevron.left")
                    .font(.system(size: vinyl ? 20 : 17, weight: .semibold))
                    .foregroundStyle(white)
                    .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("nowplaying.close")

            Spacer(minLength: 0)

            HStack(spacing: vinyl ? 4 : 18) {
                pageTab(vinyl ? "歌曲" : "播放", index: 0)
                pageTab("歌词", index: 1)
            }
            .padding(vinyl ? 4 : 0)
            .background(vinyl ? Color.black.opacity(0.20) : .clear, in: Capsule())

            Spacer(minLength: 0)

            Button { optionPanel = .more } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(white)
                    .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("nowplaying.more")
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
    }

    private func pageTab(_ label: String, index: Int) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.22)) { page = index }
        } label: {
            VStack(spacing: 4) {
                Text(label)
                    .font(.subheadline.weight(page == index ? .bold : .medium))
                    .foregroundStyle(page == index ? white : muted)
                    .lineLimit(1)
                if !vinyl {
                    Capsule().fill(page == index ? white : .clear)
                        .frame(width: 24, height: 2)
                }
            }
            .padding(.horizontal, 9)
            .frame(minWidth: 52, minHeight: 44)
            .background(vinyl && page == index ? Color.white.opacity(0.17) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(index == 0 ? "nowplaying.tab.cover" : "nowplaying.tab.lyric")
    }

    // MARK: - 封面页

    private var coverPage: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ScrollView {
                if vinyl {
                    VStack(spacing: 20) {
                        vinylArtwork(size: min(width * 0.66, max(100, height - 152)))
                        trackDetails
                    }
                    .padding(.vertical, 12)
                    .frame(minHeight: height)
                    .accessibilityIdentifier("nowplaying.layout.vinyl")
                } else {
                    HStack(spacing: width * 0.055) {
                        let side = width * 0.405
                        RemoteImageView(song: song)
                            .frame(width: side, height: side)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                        trackDetails.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.bottom, min(height * 0.17, 64))
                    .frame(minHeight: height)
                    .accessibilityIdentifier("nowplaying.layout.horizontal")
                }
            }
            .sonataHideScrollIndicators()
        }
        .padding(.horizontal, 6)
    }

    private func vinylArtwork(size: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                Circle().fill(Color(hex: 0x101015))
                ForEach(1...7, id: \.self) { ring in
                    Circle().strokeBorder(.white.opacity(0.10), lineWidth: 1)
                        .padding(CGFloat(ring) * size * 0.033)
                }
                RemoteImageView(song: song)
                    .frame(width: size * 0.47, height: size * 0.47)
                    .clipShape(Circle())
                Circle().fill(Color(hex: 0x0B0B10)).frame(width: 8, height: 8)
            }
            .frame(width: size, height: size)
            .rotationEffect(.degrees(reduceMotion ? 0 : playback.snapshot.position * 18))
            .animation(!reduceMotion && playback.snapshot.isPlaying ? .linear(duration: 0.25) : nil,
                       value: playback.snapshot.position)

            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [.white.opacity(0.85), .gray], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 6, height: size * 0.42)
                    .padding(.top, 10)
                Circle().fill(Color(hex: 0x34323C)).overlay(Circle().strokeBorder(.white.opacity(0.35)))
                    .frame(width: 24, height: 24)
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x34323C))
                    .frame(width: 11, height: 20)
                    .offset(y: size * 0.39)
            }
            .rotationEffect(.degrees(playback.snapshot.isPlaying ? 27 : 9), anchor: .top)
            .offset(x: 11, y: -4)
            .accessibilityHidden(true)
        }
        .shadow(color: .black.opacity(0.42), radius: 24, y: 12)
    }

    private var trackDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(song?.name ?? "未在播放")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    guard let song else { return }
                    library.toggleFavorite(song)
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 20))
                        .foregroundStyle(isFavorite ? DesignTokens.brandAlt : muted)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .disabled(song == nil)
            }

            HStack(spacing: 6) {
                Text(song?.artist ?? "—")
                    .font(.system(size: 14))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let song, song.source != MusicSource.localId { qualityBadge }
            }

            if !activeLyric.isEmpty {
                Text(activeLyric)
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
                    .lineLimit(vinyl ? 1 : 2)
                    .onTapGesture { withAnimation(.easeOut(duration: 0.22)) { page = 1 } }
            }
        }
        .padding(.horizontal, 4)
    }

    private var isFavorite: Bool {
        guard let song else { return false }
        return library.isFavorite(song)
    }

    private var qualityBadge: some View {
        let quality = playback.snapshot.quality
        let badge = quality.isEmpty ? "音质" : PlaybackQuality.badge(quality)
        return Button { optionPanel = .quality } label: {
            Text(badge)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color(hex: 0xFFB16C))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color(hex: 0xFFB16C).opacity(0.67), lineWidth: 1)
                )
                .frame(minWidth: 44, minHeight: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("播放音质，\(badge)")
        .accessibilityIdentifier("nowplaying.quality")
    }

    private var activeLyric: String {
        let index = activeLyricIndex
        guard playback.lyrics.indices.contains(index) else { return "" }
        return playback.lyrics[index...].prefix(vinyl ? 1 : 2).map(\.text).joined(separator: "\n")
    }

    // MARK: - 歌词页

    private var lyricPage: some View {
        let activeIndex = activeLyricIndex
        return Group {
            if playback.lyrics.isEmpty {
                Text("暂无歌词")
                    .font(.system(size: 14))
                    .foregroundStyle(muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geometry in
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(playback.lyrics.enumerated()), id: \.offset) { index, line in
                                    let active = index == activeIndex
                                    Button {
                                        playback.seek(to: TimeInterval(line.timeMs) / 1000)
                                    } label: {
                                        Text(line.text)
                                            .font(.system(size: active ? 18 : 15, weight: active ? .bold : .medium))
                                            .foregroundStyle(active ? white : muted)
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(index)
                                }
                            }
                            .padding(.vertical, max(0, (geometry.size.height - 44) / 2))
                        }
                        .sonataHideScrollIndicators()
                        .onAppear {
                            if page == 1 { proxy.scrollTo(max(0, activeIndex), anchor: .center) }
                        }
                        .sonataOnChange(of: page) { selected in
                            if selected == 1 { proxy.scrollTo(max(0, activeIndex), anchor: .center) }
                        }
                        .sonataOnChange(of: activeIndex) { index in
                            guard page == 1 else { return }
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
                                proxy.scrollTo(max(0, index), anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    private var activeLyricIndex: Int {
        LyricParser.activeIndex(in: playback.lyrics, at: playback.snapshot.position) ?? -1
    }

    // MARK: - 底部

    private var dock: some View {
        VStack(spacing: 0) {
            if let error = playback.snapshot.errorMessage, playback.snapshot.canRetry {
                Button { playback.retry() } label: {
                    Label("\(error) · 重试", systemImage: "arrow.clockwise")
                        .font(.footnote)
                        .lineLimit(2)
                        .foregroundStyle(white)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 8)
            }
            progressBar
            transport
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 10)
    }


    private var progressBar: some View {
        let duration = max(0, playback.snapshot.duration)
        let elapsed = playback.snapshot.position
        let position = elapsed.isFinite ? min(max(elapsed, 0), duration) : 0
        let songID = song?.identity
        #if os(iOS)
        let isScrubbing = dragPosition != nil
        let shown = min(dragPosition ?? position, duration)
        #else
        let isScrubbing = scrub != nil && scrub?.songID == songID
        let shown = isScrubbing ? min(scrub?.position ?? position, duration) : position
        #endif
        return VStack(spacing: 0) {
            #if os(iOS)
            touchProgressTrack(position: shown, duration: duration) { target in
                guard let songID, playback.snapshot.song?.identity == songID,
                      playback.snapshot.duration > 0 else { return }
                playback.seek(to: min(target, playback.snapshot.duration))
            }
            .id(songID)
            #else
            Slider(
                value: Binding(
                    get: { shown },
                    set: { target in
                        guard duration > 0 else { return }
                        if let scrub {
                            if scrub.songID == songID { self.scrub?.position = target }
                        } else {
                            playback.seek(to: target)
                        }
                    }
                ),
                in: 0...(duration > 0 ? duration : 1),
                onEditingChanged: { editing in
                    if editing, let songID {
                        scrub = (songID, position)
                    } else if let scrub {
                        self.scrub = nil
                        if scrub.songID == songID, duration > 0 {
                            playback.seek(to: min(scrub.position, duration))
                        }
                    }
                }
            )
            .tint(white)
            .disabled(duration <= 0)
            .frame(minHeight: 44)
            .accessibilityLabel("播放进度")
            .accessibilityValue("\(Self.format(shown)) / \(Self.format(duration))")
            #endif

            HStack {
                Text(Self.format(shown))
                    .foregroundStyle(isScrubbing ? white : muted)
                Spacer(minLength: 0)
                Text(Self.format(duration))
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(muted)
            .accessibilityHidden(true)
        }
    }

    #if os(iOS)
    private func touchProgressTrack(
        position: TimeInterval,
        duration: TimeInterval,
        seek: @escaping (TimeInterval) -> Void
    ) -> some View {
        GeometryReader { geometry in
            let thumbWidth: CGFloat = 28
            let inset = thumbWidth / 2
            let trackWidth = max(0, geometry.size.width - thumbWidth)
            let progress = duration > 0 ? position / duration : 0
            let filledWidth = trackWidth * progress
            let centerY = geometry.size.height / 2
            let seekPosition: (CGFloat) -> TimeInterval = { location in
                guard trackWidth > 0 else { return 0 }
                return duration * min(max((location - inset) / trackWidth, 0), 1)
            }

            ZStack {
                Capsule()
                    .fill(white.opacity(0.24))
                    .frame(width: trackWidth, height: 4)
                    .position(x: geometry.size.width / 2, y: centerY)
                Capsule()
                    .fill(white)
                    .frame(width: filledWidth, height: 4)
                    .position(x: inset + filledWidth / 2, y: centerY)
                Capsule()
                    .fill(white)
                    .frame(width: thumbWidth, height: 16)
                    .position(x: inset + filledWidth, y: centerY)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragPosition) { value, preview, _ in
                        preview = seekPosition(value.location.x)
                    }
                    .onEnded { value in
                        seek(seekPosition(value.location.x))
                    }
            )
        }
        .frame(height: 44)
        .accessibilityRepresentation {
            Slider(
                value: Binding(get: { position }, set: seek),
                in: 0...(duration > 0 ? duration : 1)
            )
            .accessibilityLabel("播放进度")
            .accessibilityValue("\(Self.format(position)) / \(Self.format(duration))")
        }
        .disabled(duration <= 0)
        .opacity(duration > 0 ? 1 : 0.4)
    }
    #endif

    private static func format(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            Button { playback.mode = playback.mode.next } label: {
                Image(systemName: playback.mode.symbol)
                    .font(.system(size: 20))
                    .foregroundStyle(playback.mode == .repeatAll ? muted : DesignTokens.brandAlt)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button { playback.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(playback.queue.isEmpty ? Color.white.opacity(0.3) : white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .disabled(playback.queue.isEmpty)

            Button { playback.togglePlayPause() } label: {
                ZStack {
                    Circle()
                        .strokeBorder(Color(hex: 0xC1BDCD).opacity(0.7), lineWidth: 1.4)
                        .frame(width: 60, height: 60)
                    if playback.snapshot.isLoading {
                        ProgressView().tint(white)
                    } else {
                        Image(systemName: playback.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 25))
                            .foregroundStyle(white)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(playback.snapshot.song == nil)

            Button { playback.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(playback.queue.isEmpty ? Color.white.opacity(0.3) : white)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .disabled(playback.queue.isEmpty)

            Spacer(minLength: 0)

            Button { showQueue = true } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 19))
                    .foregroundStyle(muted)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 弹层

    private var optionsSheet: some View {
        let panel = optionPanel ?? .more
        return VStack(spacing: 10) {
            HStack {
                Text(panel.title).font(.headline)
                Spacer()
                Button("完成") { optionPanel = nil }
                    .buttonStyle(.plain)
                    .foregroundStyle(white)
                    .frame(minWidth: 44, minHeight: 44)
            }
            ScrollView {
                VStack(spacing: 2) {
                    switch panel {
                    case .more:
                        optionRow("rectangle.split.2x1", "播放页样式", detail: settings.playerLayout.label) { optionPanel = .layout }
                        optionRow("speaker.wave.2", "音量") { optionPanel = .volume }
                        optionRow("speedometer", "倍速", detail: "\(PlaybackSpeedPreset.formatted(settings.playbackSpeed))×") { optionPanel = .speed }
                        optionRow("moon", "睡眠定时", detail: env.sleepTimer.active ? "已开启" : nil) { optionPanel = .sleep }
                        optionRow("slider.horizontal.3", "音效") { optionPanel = .eq }
                        if let song {
                            if song.source != MusicSource.localId {
                                optionRow("text.badge.plus", "添加到歌单") {
                                    openPlaylistAfterOptions = true
                                    optionPanel = nil
                                }
                            }
                            optionRow("info.circle", "歌曲信息") { optionPanel = .info }
                            optionRow("doc.on.doc", "复制歌名") { optionPanel = nil; copy(song) }
                        }
                    case .layout:
                        ForEach(SettingsStore.PlayerLayout.allCases) { layout in
                            optionRow(layout == .vinyl ? "record.circle" : "rectangle.split.2x1", layout.label,
                                      selected: layout == settings.playerLayout) {
                                settings.playerLayout = layout
                                optionPanel = nil
                            }
                        }
                    case .quality:
                        ForEach(PlaybackQuality.available(for: song), id: \.self) { quality in
                            optionRow("waveform", PlaybackQuality.label(quality), selected: quality == settings.playbackQuality) {
                                optionPanel = nil
                                playback.setQuality(quality)
                            }
                        }
                    case .speed:
                        ForEach(PlaybackSpeedPreset.all, id: \.self) { speed in
                            optionRow("speedometer", PlaybackSpeedPreset.label(speed), selected: speed == settings.playbackSpeed) {
                                optionPanel = nil
                                playback.setSpeed(speed)
                            }
                        }
                    case .eq:
                        Text(EqPreset.availabilityNote).font(.footnote).foregroundStyle(muted)
                        ForEach(EqPreset.presets) { preset in
                            optionRow("slider.horizontal.3", preset.label, selected: preset.id == settings.eqPreset) {
                                optionPanel = nil
                                settings.eqPreset = preset.id
                            }
                        }
                    case .volume: volumeSheet
                    case .info: infoSheet
                    case .sleep:
                        SleepTimerSheet(embedded: true).environmentObject(env)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .foregroundStyle(white)
        .background(panelBackground)
        .preferredColorScheme(.dark)
        .tint(.white)
        #if os(iOS)
        .sonataSheetHeight(panel == .more || panel == .speed || panel == .eq ? 480 : 360)
        #else
        .frame(width: 390, height: panel == .more || panel == .speed ? 480 : 360)
        #endif
    }

    private func optionRow(_ icon: String, _ title: String, detail: String? = nil,
                           selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 22).foregroundStyle(muted)
                Text(title).font(.subheadline)
                Spacer(minLength: 4)
                if let detail { Text(detail).font(.footnote).foregroundStyle(muted) }
                if selected { Image(systemName: "checkmark").font(.footnote.weight(.semibold)) }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var volumeSheet: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "speaker.wave.1").font(.system(size: 15))
                Slider(
                    value: Binding(
                        get: { settings.volume },
                        set: { playback.setVolume($0) }
                    ),
                    in: 0...1
                )
                .tint(.white)
                Text("\(Int((settings.volume * 100).rounded()))%")
                    .font(.system(size: 12).monospacedDigit())
                    .frame(width: 42, alignment: .trailing)
            }
            .foregroundStyle(muted)
        }
        .padding(.vertical, 16)
    }

    private var infoSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let song {
                RemoteImageView(song: song).frame(width: 56, height: 56)
                infoRow("歌曲", song.name)
                infoRow("艺术家", song.artist)
                infoRow("专辑", song.album)
                infoRow("来源", MusicSource.fullLabel(song.source))
                if let mvId = song.mvId, !mvId.isEmpty {
                    Button {
                        pendingMV = MvTarget(id: mvId, source: song.source, name: song.name, artist: song.artist)
                        optionPanel = nil
                    } label: {
                        Label("播放 MV", systemImage: "film")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(DesignTokens.brand.opacity(0.16))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DesignTokens.brand)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(muted)
                .frame(width: 48, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 13))
                .foregroundStyle(white)
            Spacer(minLength: 0)
        }
    }

    // MARK: - 动作

    private func copy(_ song: Song) {
        let text = "\(song.name) · \(song.artist)"
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        flash("已复制歌曲信息")
    }

    private func flash(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            await MainActor.run { toast = nil }
        }
    }

    private func finishOptions() {
        if openPlaylistAfterOptions {
            openPlaylistAfterOptions = false
            showAddPlaylist = true
        } else if let pendingMV {
            self.pendingMV = nil
            mvTarget = pendingMV
        }
    }
}

/// MV 播放的目标，供全屏页使用。列表里随手就能从一首歌构造。
struct MvTarget: Identifiable {
    var id: String
    var source: String
    var name: String
    var artist: String

    init(id: String, source: String, name: String, artist: String) {
        self.id = id
        self.source = source
        self.name = name
        self.artist = artist
    }

    /// 从歌曲构造。没有 `mvId` 时 `id` 为空 —— 入口本身已在动作面板里按 `mvId` 裁剪。
    init(song: Song) {
        self.init(
            id: song.mvId ?? "",
            source: song.source,
            name: song.name,
            artist: song.artist
        )
    }
}

/// 添加到歌单，对应 `frontend/lib/presentation/playlist/add_to_playlist_sheet.dart`。
struct AddToPlaylistSheet: View {
    let song: Song
    var followsArtwork = false
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    private var theme: SonataTheme { SonataTheme(isDark: colorScheme == .dark) }
    @State private var newName = ""
    @State private var creating = false

    var body: some View {
        VStack(spacing: 0) {
            Text("添加到歌单")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(theme.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)

            if library.playlists.isEmpty {
                Text("还没有歌单")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .padding(.vertical, 18)
            } else {
                ForEach(library.playlists) { playlist in
                    Button {
                        library.add(song, toPlaylist: playlist.id)
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: "music.note.list")
                                .font(.system(size: 13))
                                .foregroundStyle(theme.onSurfaceVariant)
                            Text(playlist.name)
                                .font(.system(size: 14))
                                .foregroundStyle(theme.onSurface)
                            Spacer(minLength: 6)
                            Text("\(playlist.songs.count)")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.onSurfaceVariant)
                        }
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().overlay(theme.outlineVariant)

            if creating {
                HStack(spacing: 8) {
                    TextField("歌单名称", text: $newName)
                        .textFieldStyle(.roundedBorder)
                    Button("创建") {
                        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        let playlist = library.createPlaylist(name: name)
                        library.add(song, toPlaylist: playlist.id)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignTokens.brand)
                }
                .padding(.top, 12)
            } else {
                Button { creating = true } label: {
                    Label("新建歌单", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.brand)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            if followsArtwork {
                (playback.currentArtworkColor ?? Color(hex: 0x888196))
                    .opacity(0.24).background(Color(hex: 0x1A1928)).ignoresSafeArea()
            } else {
                theme.surface.ignoresSafeArea()
            }
        }
        .preferredColorScheme(followsArtwork ? .dark : nil)
        .sonataSheetMedium()
    }
}
