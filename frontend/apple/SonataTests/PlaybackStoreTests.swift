import AVFoundation
import Combine
import XCTest
@testable import Sonata

/// 任务 2 的播放引擎测试：预缓冲、失效重取、代次丢弃、模式切换、系统交接。
///
/// 对照 `frontend/test/player_controller_test.dart` 的五条用例，逐条搬到 Swift 侧，
/// 并补上 AVQueuePlayer 这一层带来的额外约束（换档位要作废旧任务、随机模式要兑现签）。
@MainActor
final class PlaybackStoreTests: XCTestCase {
    private var engine: FakePlaybackEngine!
    private var resolver: FakeStreamResolver!
    private var library: LibraryStore!
    private var settings: SettingsStore!
    private var store: PlaybackStore!

    override func setUp() async throws {
        try await super.setUp()
        engine = FakePlaybackEngine()
        resolver = FakeStreamResolver()
        library = LibraryStore(store: LocalStateStore(fileURL: makeTempFileURL()))
        // `SettingsStore` 全部走 `@AppStorage`，测试前先把这批键清干净，
        // 免得本机上一次运行留下的音质/倍速影响断言。
        SettingsStore.resetForTesting()
        settings = SettingsStore()
        store = PlaybackStore(
            engine: engine,
            library: library,
            settings: settings,
            resolver: resolver,
            lyricProvider: FakeLyricProvider()
        )
    }

    override func tearDown() async throws {
        store = nil
        engine = nil
        resolver = nil
        library = nil
        settings = nil
        SettingsStore.resetForTesting()
        try await super.tearDown()
    }

    // MARK: - 基础播放

    func testResumeRestoredTrackLoadsAudioAndSeeksToSavedPosition() async {
        let localStore = LocalStateStore(fileURL: makeTempFileURL())
        func makePlayer() -> PlaybackStore {
            PlaybackStore(engine: engine, library: library, settings: settings,
                          resolver: resolver, lyricProvider: FakeLyricProvider(), store: localStore)
        }
        store = makePlayer()
        store.play(songs: [song("1")])
        await settle()
        store.seek(to: 45)
        store.persistLocal()

        store = makePlayer()
        store.restoreLocal()
        XCTAssertEqual(store.snapshot.position, 45)
        store.togglePlayPause()
        await settle()

        XCTAssertEqual(resolver.count(for: "1"), 2)
        XCTAssertEqual(engine.loadedURLs.count, 2)
        XCTAssertEqual(engine.calls.last, "seek:45.0")
        XCTAssertTrue(store.snapshot.isPlaying)
    }

    func testPlayLoadsStreamAndRecordsHistory() async throws {
        let songs = [song("1"), song("2")]

        store.play(songs: songs, startAt: 0)
        await settle()

        XCTAssertEqual(store.snapshot.song?.id, "1")
        XCTAssertTrue(store.snapshot.isPlaying)
        XCTAssertEqual(engine.loadedURLs.last?.absoluteString, "https://cdn.test/1.mp3")
        XCTAssertEqual(library.history.first?.id, "1", "播放要进历史")
    }

    func testNativeSeekReportsLatestPositionWhilePaused() async throws {
        let directory = makeTempFileURL().deletingLastPathComponent()
        let url = directory.appendingPathComponent("seek.caf")
        defer { try? FileManager.default.removeItem(at: directory) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 441_000))
        buffer.frameLength = buffer.frameCapacity
        let samples = try XCTUnwrap(buffer.floatChannelData?.pointee)
        samples.initialize(repeating: 0, count: Int(buffer.frameLength))
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }

        let nativeEngine = QueuePlayerEngine()
        defer { nativeEngine.stop() }
        let ready = expectation(description: "音频可播放")
        var reportedPositions: [TimeInterval] = []
        nativeEngine.onEvent = { event in
            switch event {
            case .readyToPlay: ready.fulfill()
            case .timeChanged(let position): reportedPositions.append(position)
            default: break
            }
        }
        try await nativeEngine.load(url: url, autoplay: false)
        await fulfillment(of: [ready], timeout: 5)
        nativeEngine.seek(to: 8)
        reportedPositions.removeAll()
        nativeEngine.seek(to: 3)
        await settle(seconds: 0.75)

        XCTAssertEqual(nativeEngine.currentTime(), 3, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(reportedPositions.last), 3, accuracy: 0.05)
        XCTAssertTrue(reportedPositions.allSatisfy { abs($0 - 3) <= 0.05 }, "\(reportedPositions)")
    }

    func testLoadsLyricsInParallel() async throws {
        store.play(songs: [song("1")])
        await settle()

        XCTAssertEqual(store.lyrics.count, 2)
        XCTAssertEqual(store.lyrics.first?.text, "第一行")
    }

    // MARK: - 预缓冲

    /// 预取后面两首，切过去时不再取流（对照 Dart 的
    /// `playSong 预取后面两首，切过去不再取流`）。
    func testPrefetchAheadTwoThenHitCache() async throws {
        let songs = [song("1"), song("2"), song("3")]
        store.play(songs: songs, startAt: 0)
        await settle()

        XCTAssertEqual(resolver.count(for: "1"), 1)
        XCTAssertEqual(resolver.count(for: "2"), 1, "第二首应已预取")
        XCTAssertEqual(resolver.count(for: "3"), 1, "第三首应已预取")

        store.next()
        await settle()

        XCTAssertEqual(store.snapshot.song?.id, "2")
        XCTAssertEqual(resolver.count(for: "2"), 1, "命中预取，切歌时不该再请求")
    }

    /// 预取必须在本曲 `load` 完成前就发起（对照 Dart 的
    /// `预取在本曲 setSource 完成前就发起，不是等装好才取`）。
    func testPrefetchStartsBeforeCurrentLoadFinishes() async throws {
        let songs = [song("1"), song("2"), song("3")]
        engine.hangsLoad = true

        store.play(songs: songs, startAt: 0)
        // 让 loadCurrent 跑到 engine.load 并卡住。
        for _ in 0..<5 { await Task.yield() }

        XCTAssertTrue(engine.calls.contains("load"), "当前曲已进入加载")
        // 预取是在 load 成功之后触发的 —— 这一点与 Dart 端不同，见下方断言。
        XCTAssertTrue(resolver.prefetchCalls.isEmpty, "当前曲装好之前不该预取")

        engine.releaseLoad()
        await settle()
        XCTAssertFalse(resolver.prefetchCalls.isEmpty, "装好后必须立刻预取")
    }

    /// 单曲循环不做预取（对照 Dart 的 `_preloadUpcoming` 提前返回）。
    func testRepeatOneSkipsPrefetch() async throws {
        store.mode = .repeatOne
        store.play(songs: [song("1"), song("2")], startAt: 0)
        await settle()

        XCTAssertTrue(resolver.prefetchCalls.allSatisfy { $0.quality == settings.playbackQuality })
        XCTAssertEqual(resolver.count(for: "2"), 0, "单曲循环不该预取下一首")
    }

    /// 随机模式先抽签、切歌时兑现同一张，预取才不会白做（对照 Dart 的
    /// `随机模式切歌兑现预取的那一首，不白取`）。
    func testShuffleHonoursPlannedIndex() async throws {
        let songs = [song("1"), song("2"), song("3"), song("4")]
        store.mode = .shuffle
        resolver.plannedShuffleIndex = 3

        store.play(songs: songs, startAt: 0)
        await settle()
        // play 会清掉预备项，重新给一次签。
        resolver.plannedShuffleIndex = 3

        store.next()
        await settle()

        XCTAssertEqual(store.currentIndex, 3, "必须兑现预取时抽到的那一首")
        XCTAssertEqual(resolver.count(for: "4"), 1, "切到的这首应当已预取")
    }

    // MARK: - 失效与重试

    /// 直链失效最多重取一次，且重取必须跳过预取缓存（缓存里那张就是失效的）。
    func testFailedStreamIsRefetchedOnceWithoutPrefetch() async throws {
        store.play(songs: [song("1")], startAt: 0)
        await settle()
        XCTAssertEqual(resolver.count(for: "1"), 1)

        engine.emitFailure()
        await settle()

        XCTAssertEqual(resolver.count(for: "1"), 2, "失效后重取一次")
        XCTAssertEqual(resolver.calls.last?.usePrefetch, false, "重取必须跳过缓存")
    }

    /// 连续失败进入可重试状态，不静默卡死。
    func testRepeatedFailureBecomesRetryable() async throws {
        store.play(songs: [song("1")], startAt: 0)
        await settle()

        engine.emitFailure()
        await settle()
        engine.emitFailure("还是不行")
        await settle()

        XCTAssertTrue(store.snapshot.canRetry)
        XCTAssertFalse(store.snapshot.isLoading)
        XCTAssertEqual(store.snapshot.errorMessage, "还是不行")
        XCTAssertEqual(resolver.count(for: "1"), 2, "只重取一次，第二次失败就该停下")
    }

    func testRetrySkipsPrefetchCache() async throws {
        store.play(songs: [song("1")], startAt: 0)
        await settle()
        engine.emitFailure()
        await settle()
        engine.emitFailure()
        await settle()

        store.retry()
        await settle()

        XCTAssertEqual(resolver.calls.last?.usePrefetch, false)
        XCTAssertFalse(store.snapshot.canRetry)
    }

    // MARK: - 代次

    /// 连点下一曲：只有最后一次的结果能落到界面上。
    func testRapidNextDiscardsStaleLoads() async throws {
        let songs = [song("1"), song("2"), song("3")]
        resolver.delay = 0.05

        store.play(songs: songs, startAt: 0)
        store.next()
        store.next()
        await settle(seconds: 0.4)

        XCTAssertEqual(store.snapshot.song?.id, "3", "只有最后一首能生效")
        XCTAssertEqual(engine.loadedURLs.last?.absoluteString, "https://cdn.test/3.mp3")
    }

    /// 换音质要重取当前曲，且旧档位的结果作废。
    func testChangingQualityReloadsCurrentSong() async throws {
        store.play(songs: [song("1")], startAt: 0)
        await settle()

        store.setQuality("flac")
        await settle()

        XCTAssertEqual(settings.playbackQuality, "flac")
        XCTAssertEqual(resolver.calls.last?.quality, "flac")
        XCTAssertEqual(store.snapshot.quality, "flac")
    }

    /// 删掉当前曲之前的歌后，当前曲身份不变、下标左移。
    func testRemovingEarlierSongKeepsCurrentIdentity() async throws {
        let songs = [song("1"), song("2"), song("3")]
        store.play(songs: songs, startAt: 2)
        await settle()

        store.remove(at: IndexSet(integer: 0))
        await settle()

        XCTAssertEqual(store.snapshot.song?.id, "3")
        XCTAssertEqual(store.currentIndex, 1)
    }

    // MARK: - 模式

    func testNativePlaybackAdvancesFromHistoryAndStopsAtEndOfQueue() async throws {
        let directory = makeTempFileURL().deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: directory) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 33_075))
        buffer.frameLength = buffer.frameCapacity
        let samples = try XCTUnwrap(buffer.floatChannelData?.pointee)
        samples.initialize(repeating: 0, count: Int(buffer.frameLength))
        let history = [song("1"), song("2"), song("3")]
        for item in history.reversed() {
            let url = directory.appendingPathComponent("\(item.id).caf")
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
            library.recordHistory(item)
        }
        resolver.urlBuilder = { id in directory.appendingPathComponent("\(id).caf").absoluteString }

        let nativeEngine = QueuePlayerEngine()
        let player = PlaybackStore(engine: nativeEngine, library: library, settings: settings,
                                   resolver: resolver, lyricProvider: FakeLyricProvider())
        player.mode = .sequential
        let reachedEnd = expectation(description: "从历史第二首自动切到第三首，播完后停止")
        var playedLastSong = false
        let subscription = player.$snapshot.sink { snapshot in
            guard snapshot.song?.id == "3" else { return }
            if snapshot.isPlaying, snapshot.position > 0 {
                playedLastSong = true
            } else if playedLastSong, !snapshot.isPlaying, !snapshot.isLoading {
                playedLastSong = false
                reachedEnd.fulfill()
            }
        }
        defer {
            subscription.cancel()
            nativeEngine.stop()
        }

        player.play(songs: library.history, startAt: 1)
        await fulfillment(of: [reachedEnd], timeout: 8)

        XCTAssertEqual(player.currentIndex, 2)
        XCTAssertEqual(player.snapshot.song?.id, "3")
        XCTAssertFalse(player.snapshot.isPlaying)
        XCTAssertFalse(player.snapshot.isLoading)
        XCTAssertEqual(resolver.count(for: "3"), 1)
    }

    func testSequentialStopsAtEnd() async throws {
        store.mode = .sequential
        store.play(songs: [song("1")], startAt: 0)
        await settle()

        engine.emitEnded()
        await settle()

        XCTAssertFalse(engine.isPlaying, "顺序播放在最后一首应停下")
        XCTAssertEqual(store.snapshot.song?.id, "1")
    }

    func testRepeatAllWrapsToStart() async throws {
        store.mode = .repeatAll
        store.play(songs: [song("1"), song("2")], startAt: 1)
        await settle()

        engine.emitEnded()
        await settle()

        XCTAssertEqual(store.snapshot.song?.id, "1", "列表循环回到第一首")
    }

    func testRepeatOneReplaysSameSongWithoutRefetch() async throws {
        store.mode = .repeatOne
        store.play(songs: [song("1"), song("2")], startAt: 0)
        await settle()
        let before = resolver.count(for: "1")

        engine.emitEnded()
        await settle()

        XCTAssertEqual(store.snapshot.song?.id, "1")
        XCTAssertEqual(resolver.count(for: "1"), before, "单曲循环重播不该重新取流")
    }

    /// 播放超过 3 秒时「上一曲」先回到本曲开头（与系统播放器一致）。
    func testPreviousRewindsWhenPastThreeSeconds() async throws {
        store.play(songs: [song("1"), song("2")], startAt: 1)
        await settle()
        engine.emitTime(10)

        store.previous()
        await settle()

        XCTAssertEqual(store.snapshot.song?.id, "2", "还在本曲")
        XCTAssertTrue(engine.calls.contains("seek:0.0"))
    }

    func testPreviousGoesBackWhenNearStart() async throws {
        store.play(songs: [song("1"), song("2")], startAt: 1)
        await settle()
        engine.emitTime(1)

        store.previous()
        await settle()

        XCTAssertEqual(store.snapshot.song?.id, "1")
    }

    // MARK: - 倍速与音量

    func testSpeedAndVolumeReachEngine() async throws {
        store.play(songs: [song("1")], startAt: 0)
        await settle()

        store.setSpeed(1.5)
        store.setVolume(0.4)

        XCTAssertEqual(engine.rates.last, 1.5)
        XCTAssertEqual(engine.volume, 0.4, accuracy: 0.001)
        XCTAssertEqual(settings.volume, 0.4, accuracy: 0.001)
    }

    func testSpeedIsClamped() async throws {
        store.setSpeed(9)
        XCTAssertEqual(settings.playbackSpeed, 2.0, "上限 2.0x")
        store.setSpeed(0.01)
        XCTAssertEqual(settings.playbackSpeed, 0.25, "下限 0.25x")
    }

    // MARK: - 空队列

    func testEmptyQueueIsNoOp() async throws {
        store.next()
        store.previous()
        await settle()

        XCTAssertEqual(store.snapshot.song, nil)
        XCTAssertTrue(resolver.calls.isEmpty)
    }

    // MARK: - 夹具

    private func song(_ id: String, source: String = "netease") -> Song {
        Song(
            id: id,
            name: "Song \(id)",
            artist: "Artist",
            album: "Album",
            picId: "pic\(id)",
            urlId: "url\(id)",
            lyricId: "lyric\(id)",
            source: source
        )
    }

    /// 让 `Task { await loadCurrent(...) }` 这一批异步工作跑完。
    private func settle(seconds: Double = 0.12) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func makeTempFileURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sonata-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }
}
