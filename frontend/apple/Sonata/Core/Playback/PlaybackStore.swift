import Foundation
import SwiftUI

/// 播放状态中枢，对应 `frontend/lib/services/player_controller.dart`。
///
/// 三条硬要求（来自计划任务 2）：
/// 1. 播放身份 = 音源 + 歌曲 ID；任务身份还要带**队列版本**与所选档位，
///    这样换音质、删歌、连点下一曲时能识别并丢弃过期结果。
/// 2. 预缓冲：提前解析下一首地址，但只把当前曲交给播放器，避免优先级倒挂。
/// 3. 直链失效最多重取一次；连续失败进入可重试状态，不静默卡死。
@MainActor
final class PlaybackStore: ObservableObject {
    @Published private(set) var snapshot = PlaybackSnapshot.idle
    @Published private(set) var queue: [QueueEntry] = []
    @Published private(set) var currentIndex: Int = 0
    @Published var mode: PlaybackMode = .repeatAll {
        didSet { invalidatePreparation(); persistHint?() }
    }
    @Published private(set) var lyrics: [LyricLine] = []
    @Published private(set) var currentArtworkColor: Color?

    private let engine: PlaybackEngine
    private let library: LibraryStore
    private let settings: SettingsStore
    private let resolver: StreamResolving
    private let lyricProvider: LyricProviding
    /// 队列与播放位置的本地落盘。为 nil 时纯内存（测试默认如此）。
    private let store: LocalStateStore?
    private let nowPlaying = NowPlayingBridge()
    private let artworkRepository: SolaraRepository?
    private var artworkTask: Task<Void, Never>?
    private var loadedSongIdentity: String?
    private var resumePosition: TimeInterval?

    /// 队列版本：任何改变队列内容/顺序的操作都要递增。
    private var queueVersion = 0
    /// 任务代次：每次「加载某首歌」递增，用来丢弃迟到的异步结果。
    private var loadToken = 0
    private var retriedOnce = false
    /// 已经因「直链快过期」补取过的歌（`source:id`），保证每首歌只补一次。
    private var refreshedForSong: String?
    private var timeObserverTask: Task<Void, Never>?

    var onStatePersist: (() -> Void)?
    var persistHint: (() -> Void)?

    private var queueUpdatedAt = Date(timeIntervalSince1970: 0)
    private var playbackUpdatedAt = Date(timeIntervalSince1970: 0)
    /// 上次写播放位置的时间，用来把每秒回调压成每 5 秒一次落盘。
    private var lastPositionFlush = Date.distantPast

    init(
        engine: PlaybackEngine,
        library: LibraryStore,
        settings: SettingsStore,
        resolver: StreamResolving,
        lyricProvider: LyricProviding,
        store: LocalStateStore? = nil,
        artworkRepository: SolaraRepository? = nil
    ) {
        self.engine = engine
        self.library = library
        self.settings = settings
        self.resolver = resolver
        self.lyricProvider = lyricProvider
        self.store = store
        self.artworkRepository = artworkRepository
        self.engine.onEvent = { [weak self] event in
            self?.handle(event)
        }
        self.nowPlaying.onCommand = { [weak self] command in
            self?.handleRemote(command)
        }
    }

    // MARK: - 队列操作

    /// 播放一个列表，从 index 开始。
    func play(songs: [Song], startAt index: Int = 0) {
        guard !songs.isEmpty else { return }
        queue = songs.map { QueueEntry(song: $0) }
        queueVersion += 1
        currentIndex = min(max(0, index), queue.count - 1)
        retriedOnce = false
        invalidatePreparation()
        Task { await loadCurrent(autoplay: true) }
    }

    func playNext(_ song: Song) {
        queue.insert(QueueEntry(song: song), at: min(currentIndex + 1, queue.count))
        queueVersion += 1
        invalidatePreparation()
        objectWillChange.send()
        persistHint?()
    }

    func append(_ song: Song) {
        queue.append(QueueEntry(song: song))
        queueVersion += 1
        objectWillChange.send()
        persistHint?()
    }

    func append(contentsOf songs: [Song]) {
        queue.append(contentsOf: songs.map { QueueEntry(song: $0) })
        queueVersion += 1
        objectWillChange.send()
        persistHint?()
    }

    func remove(at offsets: IndexSet) {
        let removedBefore = offsets.filter { $0 < currentIndex }.count
        queue.remove(atOffsets: offsets)
        currentIndex = max(0, currentIndex - removedBefore)
        queueVersion += 1
        invalidatePreparation()
        objectWillChange.send()
        persistHint?()
    }

    func move(from source: IndexSet, to destination: Int) {
        let currentIdentity = queue[safe: currentIndex]?.song.identity
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentIdentity,
           let newIndex = queue.firstIndex(where: { $0.song.identity == currentIdentity }) {
            currentIndex = newIndex
        }
        queueVersion += 1
        invalidatePreparation()
        objectWillChange.send()
        persistHint?()
    }

    func clearQueue() {
        queue = []
        currentIndex = 0
        queueVersion += 1
        invalidatePreparation()
        engine.stop()
        loadToken += 1
        loadedSongIdentity = nil
        resumePosition = nil
        artworkTask?.cancel()
        currentArtworkColor = nil
        snapshot = .idle
        nowPlaying.clear()
        persistHint?()
    }

    var currentSong: Song? { queue[safe: currentIndex]?.song }

    // MARK: - 播放控制

    func togglePlayPause() {
        if snapshot.isPlaying {
            engine.pause()
            snapshot.isPlaying = false
            nowPlaying.setPlaybackRate(0)
        } else {
            resume()
        }
    }

    private func resume() {
        guard let song = snapshot.song else { return }
        if snapshot.canRetry {
            retry()
        } else if loadedSongIdentity != song.identity {
            guard !snapshot.isLoading else { return }
            let position = snapshot.position
            Task { await loadCurrent(autoplay: true, resumeAt: position) }
        } else {
            if snapshot.duration > 0, snapshot.position >= snapshot.duration {
                seek(to: 0)
            }
            engine.play()
            snapshot.isPlaying = true
            nowPlaying.setPlaybackRate(1)
        }
    }

    /// 对应 Flutter 的 `PlayerController.pause()`：睡眠定时器到点时调用。
    func pause() {
        guard snapshot.isPlaying else { return }
        engine.pause()
        snapshot.isPlaying = false
        nowPlaying.setPlaybackRate(0)
    }

    func setVolume(_ volume: Double) {
        settings.setVolume(volume)
        engine.setVolume(Float(settings.volume))
    }

    func next(userInitiated: Bool = true) {
        guard !queue.isEmpty else { return }
        if mode == .repeatOne && !userInitiated {
            seek(to: 0)
            engine.play()
            return
        }
        let nextIndex: Int?
        switch mode {
        case .shuffle:
            // 预取时已经抽过签，这里必须兑现同一张，否则预取等于白做。
            nextIndex = resolver.takePlannedShuffleIndex() ?? randomOtherIndex()
        case .repeatOne, .repeatAll, .sequential:
            nextIndex = currentIndex + 1 < queue.count ? currentIndex + 1 : (mode == .sequential ? nil : 0)
        }
        guard let nextIndex else {
            engine.pause()
            snapshot.isPlaying = false
            nowPlaying.setPlaybackRate(0)
            if !userInitiated { persistLocal() }
            return
        }
        currentIndex = nextIndex
        retriedOnce = false
        // 注意：这里**不能**清预取缓存 —— 刚切到的这一首正是刚才预取过的，
        // 清掉就等于每切一首都重新取流，预缓冲彻底白做。
        Task { await loadCurrent(autoplay: true) }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        // 播放超过 3 秒时「上一曲」先回到本曲开头，与系统播放器一致。
        if snapshot.position > 3 {
            seek(to: 0)
            return
        }
        let previousIndex = currentIndex > 0 ? currentIndex - 1 : queue.count - 1
        currentIndex = max(0, previousIndex)
        retriedOnce = false
        Task { await loadCurrent(autoplay: true) }
    }

    func play(at index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        retriedOnce = false
        Task { await loadCurrent(autoplay: true) }
    }

    func seek(to time: TimeInterval) {
        engine.seek(to: time)
        snapshot.position = time
        nowPlaying.setElapsed(time)
    }

    func setQuality(_ quality: String) {
        guard quality != settings.playbackQuality else { return }
        settings.set(quality: quality)
        // 换档位要重取当前曲的地址，旧任务作废。
        retriedOnce = false
        invalidatePreparation()
        Task { await loadCurrent(autoplay: snapshot.isPlaying) }
    }

    func setSpeed(_ speed: Double) {
        settings.setPlaybackSpeed(speed)
        engine.setRate(Float(settings.playbackSpeed))
    }

    func retry() {
        retriedOnce = false
        resolver.invalidatePrefetch()
        Task { await loadCurrent(autoplay: true, usePrefetch: false) }
    }

    // MARK: - 加载

    private func loadCurrent(autoplay: Bool, usePrefetch: Bool = true, resumeAt: TimeInterval = 0) async {
        guard let song = currentSong else { return }
        loadToken += 1
        let token = loadToken
        let version = queueVersion
        let quality = settings.playbackQuality

        let songChanged = snapshot.song?.identity != song.identity
        if songChanged { currentArtworkColor = nil }
        loadedSongIdentity = nil
        resumePosition = resumeAt > 0 ? resumeAt : nil
        snapshot.song = song
        snapshot.isLoading = true
        snapshot.errorMessage = nil
        snapshot.canRetry = false
        snapshot.position = 0
        snapshot.duration = 0
        snapshot.quality = quality
        lyrics = []
        refreshArtwork()

        do {
            let stream = try await resolver.resolve(song: song, quality: quality, usePrefetch: usePrefetch)
            // 过期结果直接丢弃：用户已经换歌、换档或改队列。
            guard token == loadToken, version == queueVersion else { return }
            guard let url = URL(string: stream.url) else {
                throw InvalidResponseError(detail: "音频地址无效")
            }
            try await engine.load(url: url, autoplay: autoplay)
            guard token == loadToken else { return }
            loadedSongIdentity = song.identity
            engine.setRate(Float(settings.playbackSpeed))
            engine.setVolume(Float(settings.volume))
            snapshot.isLoading = false
            snapshot.isPlaying = autoplay
            snapshot.quality = stream.quality.isEmpty ? quality : stream.quality
            library.recordHistory(song)
            nowPlaying.update(song: song, duration: 0, elapsed: 0, rate: autoplay ? 1 : 0, artwork: nil)
            // 预取在装好当前曲之后立刻发起，不等歌词和封面。
            prepareNextIfNeeded()
            persistHint?()
            await loadLyrics(for: song, token: token)
        } catch {
            guard token == loadToken else { return }
            snapshot.isLoading = false
            snapshot.errorMessage = error.localizedDescription
            snapshot.canRetry = true
            snapshot.isPlaying = false
        }
    }

    func refreshArtwork() {
        artworkTask?.cancel()
        guard let song = snapshot.song, let artworkRepository else { return }
        artworkTask = Task {
            guard let image = await ArtworkProvider.image(for: song, repository: artworkRepository),
                  !Task.isCancelled, snapshot.song?.identity == song.identity else { return }
            currentArtworkColor = ArtworkColorExtractor.accentColor(from: image)
            nowPlaying.setArtwork(ArtworkProvider.mediaArtwork(from: image))
        }
    }

    private func loadLyrics(for song: Song, token: Int) async {
        guard song.source != MusicSource.localId else { return }
        if let text = try? await lyricProvider.lyric(for: song), !text.isEmpty, token == loadToken {
            lyrics = LyricParser.parse(text)
        }
    }

    // MARK: - 本地持久化

    /// 冷启动恢复队列与上次播放位置。
    ///
    /// 只恢复「队列 + 当前曲 + 位置」，不自动开始播放：iOS 上冷启动就出声
    /// 会被系统判为骚扰，Flutter 端同样是恢复后等用户点播放。
    func restoreLocal() {
        guard let snapshot = store?.load() else { return }
        if let state = snapshot.queue {
            let songs = state.songs.compactMap(Song.init(payload:))
            if !songs.isEmpty {
                queue = songs.map { QueueEntry(song: $0) }
                currentIndex = min(max(0, state.currentIndex ?? 0), queue.count - 1)
                if let raw = state.mode, let parsed = PlaybackMode(rawValue: raw) {
                    mode = parsed
                }
                queueVersion += 1
                queueUpdatedAt = state.updatedAt
            }
        }
        if let state = snapshot.playback {
            playbackUpdatedAt = state.updatedAt
            if let id = state.songId,
               let song = queue.first(where: { $0.song.identity == id })?.song {
                var restored = PlaybackSnapshot.idle
                restored.song = song
                restored.position = state.positionSeconds ?? 0
                restored.quality = state.quality ?? settings.playbackQuality
                self.snapshot = restored
                nowPlaying.update(
                    song: song,
                    duration: 0,
                    elapsed: restored.position,
                    rate: 0,
                    artwork: nil
                )
            }
        }
    }

    /// 把队列与播放位置写回本地。只改自己那两个字段，不动收藏/歌单/历史。
    func persistLocal() {
        guard let store else { return }
        var local = store.load() ?? LocalStateStore.Snapshot(
            version: 1,
            updatedAt: Date(),
            queue: nil,
            favorites: nil,
            settings: nil,
            localSongs: nil,
            playlists: nil,
            history: nil,
            playback: nil
        )
        queueUpdatedAt = Date()
        local.updatedAt = queueUpdatedAt
        local.queue = LocalStateStore.QueueState(
            updatedAt: queueUpdatedAt,
            songs: queue.map { LibraryStore.Playlist.payload($0.song) },
            currentIndex: currentIndex,
            mode: mode.rawValue
        )
        playbackUpdatedAt = queueUpdatedAt
        local.playback = LocalStateStore.PlaybackSnapshot(
            updatedAt: playbackUpdatedAt,
            songId: snapshot.song?.identity,
            positionSeconds: snapshot.position,
            quality: snapshot.quality.isEmpty ? settings.playbackQuality : snapshot.quality,
            speed: settings.playbackSpeed
        )
        store.save(local)
    }

    // MARK: - 预缓冲

    /// 只解析地址交给 resolver 的预取缓存，不塞给播放器 —— 当前曲真正切换时
    /// 才用一次 `load`，这样弱网下带宽始终优先给正在播的歌。
    ///
    /// 与 Flutter 端一致：预取在本曲**开始**时发起（和本曲取流并行，整首歌都是余量），
    /// 而不是等播完再去取。后端串行打上游接口冷启动要 600ms~2s，那时播放器已经
    /// completed，用户听到的就是上一首重播几秒再被切走。
    private func prepareNextIfNeeded() {
        resolver.prefetchUpcoming(
            queue: queue.map(\.song),
            currentIndex: currentIndex,
            mode: mode,
            quality: settings.playbackQuality,
            forceRefresh: false
        )
    }

    /// 距结尾不到 30 秒时确认一次下一首的直链是否快过期。
    ///
    /// 预取是在本曲开始时就做的，直链是带时效的签名 URL：一首超长曲目或用户中途
    /// 暂停很久之后，那张 URL 可能已经失效。所以真正需要它之前补取一次。
    private func refreshSoonExpiringPrefetch() {
        guard snapshot.isPlaying, snapshot.duration > 0 else { return }
        let remaining = snapshot.duration - snapshot.position
        guard remaining <= 30 else { return }
        let identity = snapshot.song?.identity
        guard identity != refreshedForSong else { return }
        refreshedForSong = identity
        resolver.prefetchUpcoming(
            queue: queue.map(\.song),
            currentIndex: currentIndex,
            mode: mode,
            quality: settings.playbackQuality,
            forceRefresh: true
        )
    }

    private func invalidatePreparation() {
        resolver.invalidatePrefetch()
    }

    // MARK: - 引擎事件

    private func handle(_ event: PlaybackEngineEvent) {
        switch event {
        case .readyToPlay(let duration):
            snapshot.duration = duration.isFinite ? duration : 0
            snapshot.isLoading = false
            if let position = resumePosition {
                resumePosition = nil
                seek(to: snapshot.duration > 0 ? min(position, snapshot.duration) : position)
            }
            if let song = snapshot.song {
                nowPlaying.update(
                    song: song,
                    duration: duration,
                    elapsed: snapshot.position,
                    rate: snapshot.isPlaying ? 1 : 0,
                    artwork: nil
                )
            }
        case .timeChanged(let time):
            snapshot.position = time
            nowPlaying.setElapsed(time)
            refreshSoonExpiringPrefetch()
            // 位置每秒都变，落盘按 5 秒节流，免得把磁盘写满。
            if Date().timeIntervalSince(lastPositionFlush) > 5 {
                lastPositionFlush = Date()
                persistLocal()
            }
        case .bufferedRangesChanged(let ranges):
            snapshot.bufferedRanges = ranges
        case .failed(let message):
            loadedSongIdentity = nil
            // 直链会过期：失败后最多重取一次。
            if !retriedOnce {
                retriedOnce = true
                // 预取缓存里那张就是刚失效的直链，重取时必须跳过缓存。
                resolver.invalidatePrefetch()
                let position = resumePosition ?? 0
                Task { await loadCurrent(autoplay: true, usePrefetch: false, resumeAt: position) }
            } else {
                snapshot.errorMessage = message
                snapshot.canRetry = true
                snapshot.isPlaying = false
                snapshot.isLoading = false
            }
        case .playbackEnded:
            guard loadedSongIdentity != nil, snapshot.isPlaying else { return }
            snapshot.isLoading = false
            if snapshot.duration > 0 {
                snapshot.position = snapshot.duration
                nowPlaying.setElapsed(snapshot.position)
            }
            next(userInitiated: false)
        case .stalled(let stalled):
            snapshot.isLoading = stalled
        }
    }

    private func handleRemote(_ command: NowPlayingBridge.Command) {
        switch command {
        case .play: resume()
        case .pause: engine.pause(); snapshot.isPlaying = false
        case .toggle: togglePlayPause()
        case .next: next()
        case .previous: previous()
        }
    }

    private func randomOtherIndex() -> Int? {
        guard queue.count > 1 else { return 0 }
        var candidate = Int.random(in: 0..<queue.count)
        if candidate == currentIndex {
            candidate = (candidate + 1) % queue.count
        }
        return candidate
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
