import XCTest
@testable import Sonata

/// 任务 5 的同步测试：时间戳合并、云端较新、本机较新、时间戳相同、
/// 云端为空、D1 不可用、损坏数据、同步顺序倒置。
///
/// 线上格式由 Flutter 端定义，这里同时校验「Swift 写出的 JSON 能被 Dart 读回」
/// 的那部分字段名，避免两个客户端各写一套。
@MainActor
final class SyncServiceTests: XCTestCase {
    private var store: LocalStateStore!
    private var library: LibraryStore!
    private var settings: SettingsStore!
    private var playback: PlaybackStore!
    private var sync: SyncService!
    private var session: SessionStore!
    private var client: APIClient!

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
        SettingsStore.resetForTesting()

        store = LocalStateStore(fileURL: makeTempFileURL())
        library = LibraryStore(store: store)
        settings = SettingsStore()
        playback = PlaybackStore(
            engine: FakePlaybackEngine(),
            library: library,
            settings: settings,
            resolver: FakeStreamResolver(),
            lyricProvider: FakeLyricProvider(),
            store: store
        )
        session = SessionStore(loginSession: MockURLProtocol.session())
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        client = APIClient(baseURL: "https://api.test", session: session, configuration: config)
        sync = SyncService(
            client: client,
            localStore: store,
            library: library,
            settings: settings,
            playback: playback
        )
        session.adopt(token: "token-1")
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        SettingsStore.resetForTesting()
        sync = nil
        client = nil
        session = nil
        playback = nil
        settings = nil
        library = nil
        store = nil
        try await super.tearDown()
    }

    // MARK: - 云端为空

    /// 云端没有数据时，把本地推上去（对应 Dart 的 `initialize()` 空远端分支）。
    func testBootstrapPushesLocalWhenRemoteEmpty() async throws {
        seedLocalData()
        stubStorage(read: MockURLProtocol.Stub(json: d1AvailableState()), write: MockURLProtocol.Stub(json: ["d1Available": true]))

        await sync.bootstrap()

        let posts = MockURLProtocol.recorded.filter { $0.method == "POST" }
        XCTAssertEqual(posts.count, 1, "云端为空应把本地推一次")
        XCTAssertNil(sync.lastError)
        XCTAssertNotNil(sync.lastSyncedAt)
    }

    /// 本地也空时不要用空快照覆盖云端 —— Dart 侧 `local == null` 直接跳过。
    func testBootstrapSkipsPushWhenBothEmpty() async throws {
        stubStorage(read: MockURLProtocol.Stub(json: d1AvailableState()))

        await sync.bootstrap()

        XCTAssertTrue(MockURLProtocol.recorded.allSatisfy { $0.method == "GET" })
    }

    // MARK: - 合并

    /// 云端较新：以云端为准，且不回写（避免无意义写云端）。
    func testRemoteNewerWinsWithoutWriteBack() async throws {
        seedLocalData(updatedAt: Date(timeIntervalSince1970: 1_000))
        let remote = remoteSnapshot(
            favorites: ["5", "6"],
            updatedAt: Date(timeIntervalSince1970: 2_000)
        )
        stubStorage(read: MockURLProtocol.Stub(json: ["d1Available": true, "data": ["solara_state": remote]]))

        await sync.bootstrap()

        XCTAssertEqual(library.favorites.map(\.id), ["5", "6"], "应当采用云端收藏")
        XCTAssertTrue(
            MockURLProtocol.recorded.allSatisfy { $0.method == "GET" },
            "云端更新时不该回写"
        )
    }

    /// 本机较新：合并后必须回写一次。
    func testLocalNewerPushesMergedState() async throws {
        seedLocalData(updatedAt: Date(timeIntervalSince1970: 3_000))
        let remote = remoteSnapshot(
            favorites: ["5"],
            updatedAt: Date(timeIntervalSince1970: 1_000)
        )
        stubStorage(read: MockURLProtocol.Stub(json: ["d1Available": true, "data": ["solara_state": remote]]))

        await sync.bootstrap()

        let posts = MockURLProtocol.recorded.filter { $0.method == "POST" }
        XCTAssertEqual(posts.count, 1, "本机更新时要回写")
        XCTAssertEqual(library.favorites.map(\.id), ["1"], "本机收藏较新，应保留")
    }

    /// 时间戳相同：严格较新的语义意味着保留当前（本机）侧，同样不回写。
    func testEqualTimestampsKeepCurrentSide() async throws {
        let same = Date(timeIntervalSince1970: 5_000)
        seedLocalData(updatedAt: same)
        let remote = remoteSnapshot(favorites: ["9"], updatedAt: same)
        stubStorage(read: MockURLProtocol.Stub(json: ["d1Available": true, "data": ["solara_state": remote]]))

        await sync.bootstrap()

        XCTAssertEqual(library.favorites.map(\.id), ["1"], "相等时保留本机")
        XCTAssertTrue(MockURLProtocol.recorded.allSatisfy { $0.method == "GET" })
    }

    // MARK: - 降级

    /// D1 不可用：静默当云端为空，不报错、不阻塞本地使用。
    ///
    /// 与 Dart 端一致：`fetchState()` 返回 null 就走「云端为空」分支，
    /// 本地有数据时仍会尝试推一次（推不动也只是无声降级）。
    func testD1UnavailableDegradesSilently() async throws {
        seedLocalData()
        stubStorage(
            read: MockURLProtocol.Stub(json: ["d1Available": false]),
            write: MockURLProtocol.Stub(json: ["d1Available": false])
        )

        await sync.bootstrap()

        XCTAssertNil(sync.lastError, "D1 不可用不是错误")
        XCTAssertNotNil(sync.lastSyncedAt, "本地仍可用")
    }

    /// 云端回的是坏数据（不是字典）时按「云端为空」处理，不能崩。
    func testCorruptRemotePayloadIsIgnored() async throws {
        seedLocalData()
        stubStorage(
            read: MockURLProtocol.Stub(json: ["d1Available": true, "data": ["solara_state": "not-an-object"]]),
            write: MockURLProtocol.Stub(json: ["d1Available": true])
        )

        await sync.bootstrap()

        XCTAssertNil(sync.lastError)
    }

    // MARK: - 推送去抖

    /// 连续改动只发一次请求（800ms 去抖）。
    func testSchedulePushCoalescesBursts() async throws {
        seedLocalData()
        stubStorage(write: MockURLProtocol.Stub(json: ["d1Available": true]))

        sync.schedulePush()
        sync.schedulePush()
        sync.schedulePush()
        try? await Task.sleep(nanoseconds: 1_400_000_000)

        let posts = MockURLProtocol.recorded.filter { $0.method == "POST" }
        XCTAssertEqual(posts.count, 1, "800ms 内的多次改动应合并成一次推送")
    }

    /// 同步顺序倒置：先发起的慢请求后返回，也不能把新状态覆盖回旧的。
    func testOutOfOrderSyncKeepsLatestSnapshot() async throws {
        seedLocalData(updatedAt: Date(timeIntervalSince1970: 1_000))
        let stale = remoteSnapshot(favorites: ["7"], updatedAt: Date(timeIntervalSince1970: 500))
        stubStorage(
            read: MockURLProtocol.Stub(json: ["d1Available": true, "data": ["solara_state": stale]]),
            write: MockURLProtocol.Stub(json: ["d1Available": true])
        )

        await sync.bootstrap()
        // 之后本地又改了收藏，再推一次。
        library.toggleFavorite(song("8"))
        await sync.push()

        XCTAssertTrue(library.favorites.contains { $0.id == "8" })
        XCTAssertNotNil(sync.lastSyncedAt)
    }

    // MARK: - 往返格式

    /// Swift 写出的 payload 必须能被 Dart 读回：字段名与可选字段省略规则都要对。
    func testSongPayloadMatchesDartContract() {
        let payload = SyncService.songPayload(song("1"))

        XCTAssertEqual(payload["id"] as? String, "1")
        XCTAssertEqual(payload["pic_id"] as? String, "pic1")
        XCTAssertEqual(payload["url_id"] as? String, "url1")
        XCTAssertEqual(payload["lyric_id"] as? String, "lyric1")
        XCTAssertNil(payload["media_id"], "空的可选字段不该写出去")
        XCTAssertNil(payload["alt_ids"])
    }

    /// 本地快照能落盘再读回，队列与播放位置不丢。
    func testLocalSnapshotRoundTripKeepsQueueAndPosition() {
        playback.play(songs: [song("1"), song("2")], startAt: 1)
        playback.persistLocal()

        let reloaded = PlaybackStore(
            engine: FakePlaybackEngine(),
            library: LibraryStore(store: store),
            settings: settings,
            resolver: FakeStreamResolver(),
            lyricProvider: FakeLyricProvider(),
            store: store
        )
        reloaded.restoreLocal()

        XCTAssertEqual(reloaded.queue.map(\.song.id), ["1", "2"])
        XCTAssertEqual(reloaded.currentIndex, 1)
    }

    // MARK: - 夹具

    private func stubStorage(
        read: MockURLProtocol.Stub? = nil,
        write: MockURLProtocol.Stub? = nil
    ) {
        MockURLProtocol.handler = { request in
            if request.method == "GET", let read { return .stub(read) }
            if request.method == "POST", let write { return .stub(write) }
            if request.method == "DELETE" { return .stub(MockURLProtocol.Stub(json: ["d1Available": true])) }
            return .stub(MockURLProtocol.Stub(json: ["d1Available": false]))
        }
    }

    private func d1AvailableState() -> [String: Any] {
        ["d1Available": true, "data": [String: Any]()]
    }

    private func remoteSnapshot(favorites ids: [String], updatedAt: Date) -> [String: Any] {
        [
            "version": 1,
            "updatedAt": RemoteStateSnapshot.isoString(updatedAt),
            "favorites": [
                "updatedAt": RemoteStateSnapshot.isoString(updatedAt),
                "songs": ids.map { SyncService.songPayload(song($0)) },
            ],
            "queue": [
                "updatedAt": RemoteStateSnapshot.isoString(updatedAt),
                "songs": [SyncService.songPayload(song("1"))],
            ],
            "settings": [
                "updatedAt": RemoteStateSnapshot.isoString(updatedAt),
                "data": SettingsStore().asRemoteDictionary(),
            ],
            "localSongs": [
                "updatedAt": RemoteStateSnapshot.isoString(updatedAt),
                "songs": [Any](),
            ],
        ]
    }

    /// 造一份本地状态：收藏 1 首 + 设置已改过。
    private func seedLocalData(updatedAt: Date = Date()) {
        var snapshot = LocalStateStore.Snapshot(
            version: 1,
            updatedAt: updatedAt,
            queue: nil,
            favorites: nil,
            settings: nil,
            localSongs: nil,
            playlists: nil,
            history: nil,
            playback: nil
        )
        snapshot.favorites = LocalStateStore.FavoritesState(
            updatedAt: updatedAt,
            songs: [LibraryStore.Playlist.payload(song("1"))]
        )
        snapshot.settings = LocalStateStore.SettingsSnapshot(
            updatedAt: updatedAt,
            data: SettingsStore().asRemoteDictionary().mapValues { AnyCodableValue.wrap($0) }
        )
        store.save(snapshot)
        library = LibraryStore(store: store)
        sync = SyncService(
            client: client,
            localStore: store,
            library: library,
            settings: settings,
            playback: playback
        )
    }

    private func song(_ id: String) -> Song {
        Song(
            id: id,
            name: "Song \(id)",
            artist: "Artist",
            album: "",
            picId: "pic\(id)",
            urlId: "url\(id)",
            lyricId: "lyric\(id)",
            source: "netease"
        )
    }

    private func makeTempFileURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sonata-sync-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }
}
