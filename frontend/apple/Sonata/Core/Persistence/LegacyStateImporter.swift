import Foundation

/// 从 Flutter 版留下的本地状态做一次性迁移。
///
/// Flutter 端用 `shared_preferences` 存本地状态（`frontend/lib/services/persistent_state_service.dart`），
/// 键名带 `flutter.` 前缀，值是 `jsonEncode` 出来的字符串。正式替换时 SwiftUI 版会占用同一个
/// Bundle ID，`UserDefaults.standard` 里就能看到这批 `flutter.*` 键 —— 这是唯一能「单次读取兼容键」
/// 的时机，之后就靠导出/导入与云同步（`solara_state`）。
///
/// 三条硬要求（计划任务 6）：
/// 1. **幂等**：迁移成功后写标记键，第二次运行直接返回，不会把旧数据又盖回新数据。
/// 2. **损坏即回退**：任一段解析失败就整段跳过，保留该段的新值，不影响其它段。
/// 3. **本地歌曲重新落地**：Flutter 存的是容器绝对路径，重装后 UUID 会变；能读到的文件复制进
///    新沙盒，读不到的条目丢弃，避免出现一批点不动的歌。
@MainActor
enum LegacyStateImporter {
    /// 迁移标记。写在新键空间里，与 `settings.*` 互不干扰。
    static let markerKey = "migration.legacyState.v1"

    /// Flutter `shared_preferences` 的默认前缀。
    static let prefix = "flutter."

    struct Result: Equatable {
        var queueSongs = 0
        var favorites = 0
        var playlists = 0
        var history = 0
        var localSongs = 0
        var searchHistory = 0
        var settings = false
        var skippedReason: String?

        var didAnything: Bool {
            queueSongs + favorites + playlists + history + localSongs + searchHistory > 0 || settings
        }
    }

    /// 读取兼容键并写进新的本地存储。
    ///
    /// - Parameters:
    ///   - defaults: 默认取 `.standard`；测试注入独立 suite。
    ///   - localStore: 新的本地快照存储。
    ///   - library: 迁移后的收藏/歌单/历史/本地音乐统一走它，保证 `updatedAt` 与落盘路径只有一处。
    ///   - settings: 迁移后的设置项。
    ///   - fileManager: 测试注入。
    /// - Returns: 迁移了多少条，以及被跳过的原因（用于 README 的验收记录与调试日志）。
    @discardableResult
    static func importIfNeeded(
        defaults: UserDefaults = .standard,
        localStore: LocalStateStore,
        library: LibraryStore,
        settings: SettingsStore,
        fileManager: FileManager = .default
    ) -> Result {
        var result = Result()
        // 幂等：已经迁移过就不再碰旧键，否则用户在新版里的增删会被旧数据覆盖。
        guard defaults.object(forKey: markerKey) == nil else {
            result.skippedReason = "already-migrated"
            return result
        }
        guard hasLegacyKeys(in: defaults) else {
            result.skippedReason = "no-legacy-keys"
            defaults.set(Date().timeIntervalSince1970, forKey: markerKey)
            return result
        }

        var snapshot = localStore.load() ?? LocalStateStore.Snapshot(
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
        var latest = RemoteStateSnapshot.emptyDate

        // MARK: 队列

        if let songs = decode([Song].self, from: defaults, key: "playlistSongs"), !songs.isEmpty {
            let updatedAt = date(from: defaults, key: "queueUpdatedAt") ?? Date()
            snapshot.queue = LocalStateStore.QueueState(
                updatedAt: updatedAt,
                songs: songs.map(LibraryStore.storagePayload),
                currentIndex: intValue(from: defaults, key: "queueCurrentIndex") ?? 0,
                // Dart 的 `list/single/random` 对应 Swift 的 `repeatAll/repeatOne/shuffle`；
                // Swift 多一个 `sequential`（播完停），Dart 没有，所以不会出现在旧值里。
                mode: playMode(from: defaults).rawValue
            )
            latest = max(latest, updatedAt)
            result.queueSongs = songs.count

            if let position = intValue(from: defaults, key: "lastPlaybackPosition") {
                let playbackAt = date(from: defaults, key: "queueUpdatedAt") ?? Date()
                snapshot.playback = LocalStateStore.PlaybackSnapshot(
                    updatedAt: playbackAt,
                    songId: songs.indices.contains(snapshot.queue?.currentIndex ?? 0)
                        ? songs[min(snapshot.queue?.currentIndex ?? 0, songs.count - 1)].identity
                        : songs.first?.identity,
                    positionSeconds: Double(position) / 1000,
                    quality: settings.playbackQuality,
                    speed: settings.playbackSpeed
                )
                latest = max(latest, playbackAt)
            }
        }

        // MARK: 收藏 / 歌单 / 历史 / 本地音乐 / 搜索历史

        if let songs = decode([Song].self, from: defaults, key: "favoriteSongs") {
            let updatedAt = date(from: defaults, key: "favoritesUpdatedAt") ?? Date()
            snapshot.favorites = LocalStateStore.FavoritesState(
                updatedAt: updatedAt,
                songs: songs.map(LibraryStore.storagePayload)
            )
            latest = max(latest, updatedAt)
            result.favorites = songs.count
        }

        if let payloads = decode([[String: AnyCodableValue]].self, from: defaults, key: "userPlaylists") {
            let updatedAt = date(from: defaults, key: "playlistsUpdatedAt") ?? Date()
            snapshot.playlists = LocalStateStore.PlaylistsState(
                updatedAt: updatedAt,
                playlists: payloads.compactMap(playlist(from:))
            )
            latest = max(latest, updatedAt)
            result.playlists = snapshot.playlists?.playlists.count ?? 0
        }

        if let entries = decode([HistoryEntryPayload].self, from: defaults, key: "listenHistory") {
            // Flutter 的历史是 `{song, playedAt}`；Swift 只留歌曲本身，时间顺序靠数组顺序。
            let songs = entries.sorted { $0.playedAt > $1.playedAt }.map(\.song)
            let updatedAt = date(from: defaults, key: "historyUpdatedAt") ?? Date()
            snapshot.history = LocalStateStore.HistoryState(
                updatedAt: updatedAt,
                songs: songs.prefix(200).map(LibraryStore.storagePayload)
            )
            latest = max(latest, updatedAt)
            result.history = min(songs.count, 200)
        }

        if let songs = decode([Song].self, from: defaults, key: "localSongs") {
            let updatedAt = date(from: defaults, key: "localSongsUpdatedAt") ?? Date()
            let rescued = songs.compactMap { rebaseLocalSong($0, fileManager: fileManager) }
            snapshot.localSongs = LocalStateStore.LocalSongsState(
                updatedAt: updatedAt,
                songs: rescued.map(LibraryStore.storagePayload)
            )
            latest = max(latest, updatedAt)
            result.localSongs = rescued.count
        }

        if let history = decode([String].self, from: defaults, key: "searchHistory") {
            snapshot.searchHistory = history
            result.searchHistory = history.count
        }

        // MARK: 设置

        if let raw = decode([String: AnyCodableValue].self, from: defaults, key: "settings") {
            let data = raw.mapValues(\.anyValue)
            settings.apply(remote: data)
            let updatedAt = date(from: defaults, key: "settingsUpdatedAt") ?? Date()
            snapshot.settings = LocalStateStore.SettingsSnapshot(
                updatedAt: updatedAt,
                data: raw
            )
            latest = max(latest, updatedAt)
            result.settings = true
        }

        if latest > RemoteStateSnapshot.emptyDate {
            snapshot.updatedAt = latest
        }
        localStore.save(snapshot)
        // 收藏/歌单/历史/本地音乐刚写进了快照，内存里的 LibraryStore 要重读一次才看得见。
        library.reloadFromDisk()

        if result.didAnything {
            defaults.set(Date().timeIntervalSince1970, forKey: markerKey)
        } else {
            result.skippedReason = result.skippedReason ?? "nothing-usable"
        }
        return result
    }

    // MARK: - 兼容键探测

    /// 只要能看到任一 `flutter.` 开头的键就认为有旧数据。
    static func hasLegacyKeys(in defaults: UserDefaults) -> Bool {
        defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix(prefix) }
    }

    // MARK: - 解码辅助

    /// Flutter 用 `jsonEncode` 把值存成字符串，所以先按字符串拿，再当 JSON 解析。
    /// 也兼容直接存成对象/数组的情形（旧版本 `shared_preferences` 行为）。
    private static func decode<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, key: String) -> T? {
        if let raw = defaults.string(forKey: prefix + key) {
            guard let data = raw.data(using: .utf8) else { return nil }
            if let value = try? decoder.decode(type, from: data) {
                return value
            }
            // `Song` 的字段在 Flutter 里是松类型的，直接按 `Song` 解可能失败，
            // 退回成通用容器再逐条转 —— 这一步同时也是「损坏数据回退」的兜底。
            return decodeLoosely(type, from: data)
        }
        if let any = defaults.object(forKey: prefix + key) {
            return decodeLoosely(type, from: any)
        }
        return nil
    }

    private static func decodeLoosely<T>(_ type: T.Type, from data: Data) -> T? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return decodeLoosely(type, from: object)
    }

    private static func decodeLoosely<T>(_ type: T.Type, from object: Any) -> T? {
        switch type {
        case is [Song].Type:
            guard let list = object as? [[String: Any]] else { return nil }
            return list.compactMap { Song.from(json: $0) } as? T
        case is [HistoryEntryPayload].Type:
            guard let list = object as? [[String: Any]] else { return nil }
            return list.compactMap { HistoryEntryPayload(json: $0) } as? T
        case is [[String: AnyCodableValue]].Type:
            guard let list = object as? [[String: Any]] else { return nil }
            return list.map { $0.mapValues(AnyCodableValue.wrap) } as? T
        case is [String: AnyCodableValue].Type:
            guard let dict = object as? [String: Any] else { return nil }
            return dict.mapValues(AnyCodableValue.wrap) as? T
        case is [String].Type:
            guard let list = object as? [Any] else { return nil }
            return list.map { "\($0)" } as? T
        default:
            return nil
        }
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// `{song, playedAt}` 的中间形态，只为对齐 Flutter 的 `HistoryEntry`。
    struct HistoryEntryPayload: Decodable {
        var song: Song
        var playedAt: Date

        init(song: Song, playedAt: Date) {
            self.song = song
            self.playedAt = playedAt
        }

        init?(json: [String: Any]) {
            guard let songJSON = json["song"] as? [String: Any],
                  let song = Song.from(json: songJSON) else { return nil }
            self.song = song
            if let raw = json["playedAt"] as? String, let date = LegacyStateImporter.lenientDate(raw) {
                self.playedAt = date
            } else {
                self.playedAt = Date(timeIntervalSince1970: 0)
            }
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            song = try container.decode(Song.self, forKey: .song)
            // Flutter 的 `playedAt` 是 `DateTime.now().toIso8601String()`，**不带时区后缀**
            // （真机数据实测形如 `2026-11-28T22:37:59.517481`），所以不能只看 ISO8601DateFormatter。
            let raw = try container.decodeIfPresent(String.self, forKey: .playedAt) ?? ""
            playedAt = LegacyStateImporter.lenientDate(raw) ?? Date(timeIntervalSince1970: 0)
        }

        enum CodingKeys: String, CodingKey { case song, playedAt }
    }

    private static func playlist(from payload: [String: AnyCodableValue]) -> LocalStateStore.PlaylistPayload? {
        let dict = payload.mapValues(\.anyValue)
        guard let id = dict["id"] as? String, let name = dict["name"] as? String else { return nil }
        let songs = (dict["songs"] as? [[String: Any]] ?? []).compactMap { Song.from(json: $0) }
        let createdAt = (dict["createdAt"] as? String).flatMap(RemoteStateSnapshot.isoDate) ?? Date()
        return LocalStateStore.PlaylistPayload(
            id: id,
            name: name,
            createdAt: createdAt,
            songs: songs.map(LibraryStore.storagePayload)
        )
    }

    // MARK: - 播放模式

    /// Dart `PlayMode` 只有 `list/single/random` 三种，名字和 Swift 的完全不同，
    /// 直接塞进 `PlaybackMode(rawValue:)` 会静默回落成默认值 —— 用户会发现模式被重置。
    nonisolated static func playMode(from defaults: UserDefaults) -> PlaybackMode {
        let raw = defaults.string(forKey: prefix + "queuePlayMode") ?? ""
        switch raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) {
        case "single": return .repeatOne
        case "random": return .shuffle
        case "list": return .repeatAll
        default: return .repeatAll // Dart 默认值就是 PlayMode.list
        }
    }

    // MARK: - 本地歌曲重定向

    /// Flutter 本地歌曲的 `id`/`urlId` 是容器绝对路径，重装后 UUID 变了。
    /// 能读到的文件复制进新沙盒，读不到的返回 nil（丢弃）。
    nonisolated static func rebaseLocalSong(_ song: Song, fileManager: FileManager) -> Song? {
        guard song.source == MusicSource.localId else { return song }
        let raw = song.urlId.hasPrefix("file://") ? song.urlId : "file://" + song.urlId
        guard let url = URL(string: raw), fileManager.fileExists(atPath: url.path) else { return nil }
        guard let imported = LocalFileAccess.importFile(at: url) else { return nil }
        // 保留原歌名/歌手（容器路径拆出来的名字往往带编号，不是用户看到的那个）。
        return Song(
            id: imported.id,
            name: song.name,
            artist: song.artist,
            album: song.album,
            picId: song.picId,
            urlId: imported.urlId,
            lyricId: song.lyricId,
            source: MusicSource.localId
        )
    }

    // MARK: - 标量

    private static func intValue(from defaults: UserDefaults, key: String) -> Int? {
        if let value = defaults.object(forKey: prefix + key) as? Int { return value }
        if let raw = defaults.string(forKey: prefix + key), let value = Int(raw) { return value }
        return nil
    }

    private static func date(from defaults: UserDefaults, key: String) -> Date? {
        guard let raw = defaults.string(forKey: prefix + key) else { return nil }
        return lenientDate(raw)
    }

    /// 旧数据里的时间格式比 `ISO8601DateFormatter` 宽容得多：
    /// - `"2026-11-28T14:37:59.393564Z"`（带 Z，6 位小数）
    /// - `"2026-11-28T22:37:59.517481"`（`DateTime.now().toIso8601String()`，**无时区**，本地时间）
    /// - 外面还可能套一层 JSON 引号（`""2026-…""`）
    nonisolated static func lenientDate(_ raw: String) -> Date? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 最多剥两层引号：真机数据实测是 `""2026-11-28T14:37:59.393564Z""`。
        for _ in 0..<2 where text.hasPrefix("\"") && text.hasSuffix("\"") && text.count > 2 {
            text = String(text.dropFirst().dropLast())
        }
        guard !text.isEmpty else { return nil }
        if let date = RemoteStateSnapshot.isoDate(text) { return date }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    // MARK: - 测试辅助

    /// 测试里清掉标记与所有 `flutter.*` 键。
    static func resetForTesting(defaults: UserDefaults) {
        defaults.removeObject(forKey: markerKey)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
