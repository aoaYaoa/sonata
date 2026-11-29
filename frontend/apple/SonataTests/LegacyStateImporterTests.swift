import XCTest
@testable import Sonata

/// 旧版（Flutter）本地状态迁移的验证。
///
/// 计划任务 6 要求覆盖：单次读取兼容键、迁移幂等、数据损坏回退、离线容器里的
/// 本地歌曲可访问、签名/Bundle ID 变化后的情形。签名与 Bundle ID 的运行期验证
/// 只能在真机上做（见 `frontend/apple/README.md` 的验收记录），这里覆盖前四项。
@MainActor
final class LegacyStateImporterTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var stateURL: URL!
    private var localStore: LocalStateStore!
    private var library: LibraryStore!
    private var settings: SettingsStore!

    override func setUp() {
        super.setUp()
        suiteName = "sonata.legacy.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        LegacyStateImporter.resetForTesting(defaults: defaults)
        stateURL = makeTempFileURL()
        localStore = LocalStateStore(fileURL: stateURL)
        library = LibraryStore(store: localStore)
        SettingsStore.resetForTesting()
        settings = SettingsStore()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: stateURL)
        SettingsStore.resetForTesting()
        super.tearDown()
    }

    // MARK: - 基本迁移

    func testImportsQueueFavoritesPlaylistsAndHistory() {
        seedLegacyState()

        let result = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )

        XCTAssertNil(result.skippedReason)
        XCTAssertEqual(result.queueSongs, 2)
        XCTAssertEqual(result.favorites, 1)
        XCTAssertEqual(result.playlists, 1)
        XCTAssertEqual(result.history, 1)
        XCTAssertTrue(result.settings)

        let snapshot = localStore.load()
        XCTAssertEqual(snapshot?.queue?.songs.count, 2)
        XCTAssertEqual(snapshot?.queue?.currentIndex, 1)
        XCTAssertEqual(snapshot?.favorites?.songs.count, 1)
        XCTAssertEqual(snapshot?.playlists?.playlists.first?.name, "深夜通勤")
        XCTAssertEqual(snapshot?.searchHistory, ["晴天", "夜曲"])
        // 内存里的 LibraryStore 也要跟着刷新，否则界面还是空的。
        XCTAssertEqual(library.favorites.count, 1)
        XCTAssertEqual(library.playlists.count, 1)
        XCTAssertEqual(library.history.count, 1)
        XCTAssertEqual(settings.searchSource, "tencent")
        XCTAssertEqual(settings.volume, 0.42, accuracy: 0.001)
    }

    func testMusicSourceUsesLegacyDiscoverPreferenceAndExportsTheSharedSelection() {
        UserDefaults.standard.set("tencent", forKey: "settings.discoverSource")
        let restored = SettingsStore()
        XCTAssertEqual(restored.searchSource, "tencent")

        restored.searchSource = "kugou"
        XCTAssertEqual(SettingsStore().searchSource, "kugou")
        XCTAssertEqual(restored.asRemoteDictionary()["searchSource"] as? String, "kugou")
        XCTAssertEqual(restored.asRemoteDictionary()["discoverSource"] as? String, "kugou")

        restored.apply(remote: ["searchSource": "tencent", "discoverSource": "netease"])
        XCTAssertEqual(restored.asRemoteDictionary()["discoverSource"] as? String, "tencent")
    }

    /// Dart 的 `PlayMode` 名字（`list/single/random`）与 Swift 的枚举完全不同，
    /// 直接拿 rawValue 比对会静默回落成默认值。
    func testPlayModeNamesAreTranslated() {
        for (dart, swift) in [("list", PlaybackMode.repeatAll), ("single", PlaybackMode.repeatOne), ("random", PlaybackMode.shuffle)] {
            let suite = "sonata.playmode.\(UUID().uuidString)"
            let local = UserDefaults(suiteName: suite)!
            defer { local.removePersistentDomain(forName: suite) }

            local.set("\"\(dart)\"", forKey: "flutter.queuePlayMode")
            XCTAssertEqual(LegacyStateImporter.playMode(from: local), swift, "Dart 的 \(dart) 应映射到 \(swift)")
        }
        // 缺键时按 Dart 的默认值 `PlayMode.list` 处理。
        XCTAssertEqual(LegacyStateImporter.playMode(from: defaults), .repeatAll)
    }

    // MARK: - 幂等

    func testSecondRunIsNoOp() {
        seedLegacyState()
        _ = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )

        // 用户在新版里取消收藏（seed 里收藏的是 netease:999 稻香）。
        library.toggleFavorite(song("netease", "999", name: "稻香", artist: "周杰伦"))
        XCTAssertEqual(library.favorites.count, 0)

        let second = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )
        XCTAssertEqual(second.skippedReason, "already-migrated")
        XCTAssertEqual(library.favorites.count, 0, "第二次运行不能把旧收藏盖回来")
    }

    func testNoLegacyKeysMarksMigrationDone() {
        let result = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )
        XCTAssertEqual(result.skippedReason, "no-legacy-keys")
        XCTAssertNotNil(defaults.object(forKey: LegacyStateImporter.markerKey))
    }

    // MARK: - 损坏回退

    func testCorruptSegmentIsSkippedWithoutLosingOthers() {
        seedLegacyState()
        // 收藏段写成坏 JSON，队列/歌单仍然是好的。
        defaults.set("{not json", forKey: "flutter.favoriteSongs")

        let result = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )

        XCTAssertNil(result.skippedReason)
        XCTAssertEqual(result.favorites, 0, "坏的那段跳过")
        XCTAssertEqual(result.queueSongs, 2, "好的一段照常迁")
        XCTAssertNil(localStore.load()?.favorites, "坏段不写空值，保留将来云端修复的机会")
        XCTAssertEqual(library.favorites.count, 0)
    }

    func testWrongShapeIsIgnored() {
        seedLegacyState()
        // 对象写成了数组，形状不对。
        defaults.set("{\"a\":1}", forKey: "flutter.userPlaylists")

        let result = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )
        XCTAssertEqual(result.playlists, 0)
        XCTAssertEqual(library.playlists.count, 0)
    }

    // MARK: - 本地歌曲重定向

    func testOfflineContainerLocalSongIsDropped() {
        // Flutter 容器 UUID 变了以后，旧绝对路径读不到 —— 这条必须丢弃，
        // 不能留在列表里变成点了没反应的僵尸条目。
        let missing = Song(
            id: "/var/mobile/Containers/Data/Application/OLD/Documents/x.mp3",
            name: "老容器",
            artist: "本地",
            album: "",
            urlId: "/var/mobile/Containers/Data/Application/OLD/Documents/x.mp3",
            source: MusicSource.localId
        )
        defaults.set(json([payload(missing)]), forKey: "flutter.localSongs")
        defaults.set("\"2026-11-01T00:00:00.000Z\"", forKey: "flutter.localSongsUpdatedAt")

        let result = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )
        XCTAssertEqual(result.localSongs, 0, "读不到的文件要丢掉")
        XCTAssertEqual(localStore.load()?.localSongs?.songs.count, 0)
    }

    func testReadableLocalSongIsRebasedIntoSandbox() throws {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent("legacy-\(UUID().uuidString).mp3")
        try Data("fake-audio".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let old = Song(
            id: source.path,
            name: "夜曲",
            artist: "周杰伦",
            album: "",
            urlId: source.path,
            source: MusicSource.localId
        )
        defaults.set(json([payload(old)]), forKey: "flutter.localSongs")
        defaults.set("\"2026-11-01T00:00:00.000Z\"", forKey: "flutter.localSongsUpdatedAt")

        let result = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )

        XCTAssertEqual(result.localSongs, 1)
        let migrated = localStore.load()?.localSongs?.songs.first.flatMap {
            Song.from(json: $0.mapValues(\.anyValue))
        }
        XCTAssertEqual(migrated?.name, "夜曲", "保留用户看到的歌名，不用容器文件名")
        XCTAssertEqual(migrated?.artist, "周杰伦")
        XCTAssertEqual(migrated?.source, MusicSource.localId)
        // urlId 换成了新沙盒里的文件名，且文件真的存在。
        guard let urlId = migrated?.urlId else { return XCTFail("缺少 urlId") }
        XCTAssertFalse(urlId.hasPrefix("/"), "不应再是旧容器的绝对路径")
        let landed = LocalFileAccess.musicDirectory.appendingPathComponent(urlId)
        XCTAssertTrue(FileManager.default.fileExists(atPath: landed.path))
        try? FileManager.default.removeItem(at: landed)
    }

    // MARK: - 时间戳

    func testSnapshotTimestampUsesLegacyUpdatedAt() {
        seedLegacyState()
        _ = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )
        let snapshot = localStore.load()
        let expected = RemoteStateSnapshot.isoDate("2026-11-10T12:00:00.000Z")
        XCTAssertEqual(snapshot?.updatedAt, expected, "快照时间要取旧数据里最新的那一段，不能是 now")
    }

    // MARK: - 真机数据形状

    /// `Fixtures/flutter-preferences.json` 是从真机 Flutter 版 plist 脱敏提取的形状：
    /// 时间戳外面套两层引号、`playedAt` 不带时区、标量是字符串。这个用例保证迁移能吃下真东西。
    func testMigratesRealDevicePreferenceShape() throws {
        let fixture = try XCTUnwrap(
            Bundle(for: LegacyStateImporterTests.self)
                .url(forResource: "flutter-preferences", withExtension: "json")
        )
        let dict = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any]
        )
        for (key, value) in dict where key.hasPrefix("flutter.") {
            defaults.set(value, forKey: key)
        }

        let result = LegacyStateImporter.importIfNeeded(
            defaults: defaults,
            localStore: localStore,
            library: library,
            settings: settings
        )

        XCTAssertNil(result.skippedReason)
        XCTAssertEqual(result.queueSongs, 3)
        XCTAssertEqual(result.history, 2)
        XCTAssertTrue(result.settings)

        let snapshot = try XCTUnwrap(localStore.load())
        XCTAssertEqual(snapshot.queue?.currentIndex, 1)
        XCTAssertEqual(snapshot.queue?.mode, PlaybackMode.repeatAll.rawValue, "\"list\" 应映射到 repeatAll")
        // 191255 毫秒 → 191.255 秒；这是 Flutter 存的单位。
        XCTAssertEqual(snapshot.playback?.positionSeconds ?? 0, 191.255, accuracy: 0.001)
        XCTAssertEqual(snapshot.playback?.songId, "netease:3463348970", "位置跟着 currentIndex 走")

        // 队列时间戳剥掉两层引号后能解析成真实时间，而不是 now。
        // 精度只能比到秒：`LocalStateStore` 用 `.iso8601` 编码，落盘时本来就丢掉小数秒。
        let expected = try XCTUnwrap(RemoteStateSnapshot.isoDate("2026-11-28T14:37:59.393564Z"))
        let actual = try XCTUnwrap(snapshot.queue?.updatedAt)
        XCTAssertEqual(actual.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 1.0)

        // 历史按 playedAt 倒序，最新的在前；playedAt 无时区也要能解析（否则两条都是 epoch 0）。
        XCTAssertEqual(snapshot.history?.songs.count, 2)
        let first = snapshot.history?.songs.first.flatMap { Song.from(json: $0.mapValues(\.anyValue)) }
        XCTAssertEqual(first?.id, "3465263021", "22:37:59 那条比 22:37:38 新")
        XCTAssertEqual(settings.searchSource, "netease")
        XCTAssertEqual(settings.volume, 0.2, accuracy: 0.001)
    }

    func testLenientDateAcceptsEveryLegacyShape() {
        let withFractionAndZone = LegacyStateImporter.lenientDate("\"2026-11-28T14:37:59.393564Z\"")
        XCTAssertNotNil(withFractionAndZone)
        let doubleQuoted = LegacyStateImporter.lenientDate("\"\"2026-11-28T14:37:59.393564Z\"\"")
        XCTAssertEqual(withFractionAndZone, doubleQuoted, "双层引号要剥掉")
        XCTAssertNotNil(LegacyStateImporter.lenientDate("2026-11-28T22:37:59.517481"), "无时区后缀")
        XCTAssertNotNil(LegacyStateImporter.lenientDate("2026-11-28T22:37:59"))
        XCTAssertNil(LegacyStateImporter.lenientDate(""))
        XCTAssertNil(LegacyStateImporter.lenientDate("不是时间"))
    }

    // MARK: - 夹具

    private func seedLegacyState() {
        let one = payload(song("netease", "186016", name: "晴天", artist: "周杰伦"))
        let two = payload(song("tencent", "003OUlho2HcRHC", name: "夜曲", artist: "周杰伦"))
        let playlist = payload(song("netease", "999", name: "稻香", artist: "周杰伦"))

        defaults.set(json([one, two]), forKey: "flutter.playlistSongs")
        defaults.set("1", forKey: "flutter.queueCurrentIndex")
        defaults.set("\"list\"", forKey: "flutter.queuePlayMode")
        defaults.set("\"2026-11-10T12:00:00.000Z\"", forKey: "flutter.queueUpdatedAt")
        defaults.set("42000", forKey: "flutter.lastPlaybackPosition")
        defaults.set("180000", forKey: "flutter.lastPlaybackDuration")

        defaults.set(json([playlist]), forKey: "flutter.favoriteSongs")
        defaults.set("\"2026-11-09T08:00:00.000Z\"", forKey: "flutter.favoritesUpdatedAt")

        defaults.set(
            json([[
                "id": UUID().uuidString,
                "name": "深夜通勤",
                "createdAt": "2026-11-01T00:00:00.000Z",
                "updatedAt": "2026-11-08T00:00:00.000Z",
                "songs": [playlist],
            ]]),
            forKey: "flutter.userPlaylists"
        )
        defaults.set("\"2026-11-09T00:00:00.000Z\"", forKey: "flutter.playlistsUpdatedAt")

        defaults.set(
            json([["song": one, "playedAt": "2026-11-07T20:00:00.000Z"]]),
            forKey: "flutter.listenHistory"
        )
        defaults.set("\"2026-11-09T00:00:00.000Z\"", forKey: "flutter.historyUpdatedAt")

        defaults.set(json(["晴天", "夜曲"]), forKey: "flutter.searchHistory")

        defaults.set(
            json([
                "playbackQuality": "320",
                "volume": 0.42,
                "searchSource": "tencent",
                "discoverSource": "netease",
                "debugMode": true,
                "themeMode": "dark",
                "eqPreset": "rock",
                "playbackSpeed": 1.25,
            ]),
            forKey: "flutter.settings"
        )
        defaults.set("\"2026-11-06T00:00:00.000Z\"", forKey: "flutter.settingsUpdatedAt")
    }

    private func json(_ object: Any) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), as: UTF8.self)
    }

    private func payload(_ song: Song) -> [String: Any] {
        LibraryStore.storagePayload(song).mapValues(\.anyValue)
    }

    private func song(_ source: String, _ id: String, name: String = "歌", artist: String = "歌手") -> Song {
        Song(
            id: id,
            name: name,
            artist: artist,
            album: "",
            urlId: id,
            source: source
        )
    }

    private func makeTempFileURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("sonata-legacy-\(UUID().uuidString).json")
    }
}
