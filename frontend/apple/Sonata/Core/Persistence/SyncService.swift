import Foundation

/// 云同步，对应 `frontend/lib/services/sync_controller.dart` +
/// `frontend/lib/services/remote_storage_service.dart`。
///
/// 语义必须与 Dart 端一致：
/// - key 固定 `solara_state`，不随品牌改名。
/// - `fetchState` 要求 `data.d1Available == true` 且 `data.data[key]` 是对象。
/// - 合并用逐子状态 `updatedAt` 比较；只在本地确实更新时才写回云端。
/// - `d1Available == false` 时静默降级为纯本地模式。
@MainActor
final class SyncService: ObservableObject {
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var syncing = false
    @Published private(set) var initialized = false

    private let client: APIClient
    private let localStore: LocalStateStore
    private let library: LibraryStore
    private let settings: SettingsStore
    private weak var playback: PlaybackStore?
    private let key = AppConfig.remoteStateKey
    private let debounceInterval: TimeInterval = 0.8

    private var debounceTask: Task<Void, Never>?

    init(
        client: APIClient,
        localStore: LocalStateStore,
        library: LibraryStore,
        settings: SettingsStore,
        playback: PlaybackStore
    ) {
        self.client = client
        self.localStore = localStore
        self.library = library
        self.settings = settings
        self.playback = playback
    }

    // MARK: - 启动

    func bootstrap() async {
        initialized = true
        syncing = true
        defer {
            syncing = false
            objectWillChange.send()
        }
        do {
            let local = buildLocalSnapshot()
            guard let remote = try await fetchState() else {
                // 云端为空：把本地推上去。本地也空（首次启动）就什么都不做，
                // 与 Dart 端 `initialize()` 在 `local == null && remote == null` 时静默返回一致。
                if let local {
                    persist(local)
                    _ = try? await saveState(local)
                }
                markSuccess()
                return
            }
            // 本地没有可合并的东西时直接用云端，不做无意义合并。
            let merged = local.map { $0.mergeWith(remote) } ?? remote
            persist(merged)
            // 只有本地确实更新时才回写，避免无意义写云端。
            if merged.updatedAt > remote.updatedAt {
                _ = try? await saveState(merged)
            }
            markSuccess()
        } catch {
            markFailure(error)
        }
    }

    /// 本地改动后延迟推送，800ms 内多次改动只发一次。
    func schedulePush() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(0.8 * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self.push()
        }
    }

    func push() async {
        // 本地一点数据都没有时不推空快照上去，免得把云端覆盖成空。
        guard let snapshot = buildLocalSnapshot() else {
            markSuccess()
            return
        }
        persist(snapshot)
        syncing = true
        defer { syncing = false; objectWillChange.send() }
        do {
            _ = try await saveState(snapshot)
            markSuccess()
        } catch {
            markFailure(error)
        }
    }

    func pullNow() async {
        syncing = true
        defer { syncing = false; objectWillChange.send() }
        do {
            guard let remote = try await fetchState() else { return }
            guard let local = buildLocalSnapshot() else {
                persist(remote)
                markSuccess()
                return
            }
            let merged = local.mergeWith(remote)
            persist(merged)
            markSuccess()
        } catch {
            markFailure(error)
        }
    }

    // MARK: - 远端

    /// `GET /api/storage?keys=solara_state`
    func fetchState() async throws -> RemoteStateSnapshot? {
        let result = try await client.get("/api/storage", query: ["keys": key])
        let dict = try result.dictionary()
        guard (dict["d1Available"] as? Bool) == true else { return nil }
        guard let data = dict["data"] as? [String: Any] else { return nil }
        guard let payload = data[key] as? [String: Any] else { return nil }
        return RemoteStateSnapshot.from(json: payload)
    }

    /// `POST /api/storage` body `{data: {solara_state: {…}}}`
    func saveState(_ snapshot: RemoteStateSnapshot) async throws -> Bool {
        let body: [String: Any] = ["data": [key: snapshot.toJSON()]]
        let result = try await client.postJSON("/api/storage", body: body)
        let dict = try result.dictionary()
        return (dict["d1Available"] as? Bool) == true
    }

    func deleteRemoteState() async throws {
        _ = try await client.deleteJSON("/api/storage", body: ["keys": [key]])
    }

    // MARK: - 本地快照装配

    /// 装配本地快照。本地一份状态都没落过盘时返回 nil —— 对应 Dart 端
    /// `_loadLocalSnapshot()` 里「四个子状态全为 null 就返回 null」的分支。
    ///
    /// 时间戳必须取**落盘时记的**那个，不能用 `Date()`：用 now 会让每次推送都
    /// 显得比云端新，合并时永远本机胜出、每次都白写一遍云端。
    func buildLocalSnapshot() -> RemoteStateSnapshot? {
        guard let local = localStore.load() else { return nil }

        let queue = makeSubState(
            updatedAt: local.queue?.updatedAt,
            payload: ["songs": playback?.queue.map { Self.songPayload($0.song) } ?? []],
            hasData: !(playback?.queue.isEmpty ?? true)
        )
        let favorites = makeSubState(
            updatedAt: local.favorites?.updatedAt,
            payload: ["songs": library.favorites.map(Self.songPayload)],
            hasData: !library.favorites.isEmpty
        )
        let settingsState = makeSubState(
            updatedAt: local.settings?.updatedAt,
            payload: ["data": settings.asRemoteDictionary()],
            hasData: local.settings != nil
        )
        let localSongs = makeSubState(
            updatedAt: local.localSongs?.updatedAt,
            payload: ["songs": library.localSongs.map(Self.songPayload)],
            hasData: !library.localSongs.isEmpty
        )

        guard queue != nil || favorites != nil || settingsState != nil || localSongs != nil else {
            return nil
        }
        var snapshot = RemoteStateSnapshot(version: 1, updatedAt: RemoteStateSnapshot.emptyDate)
        snapshot.queue = queue
        snapshot.favorites = favorites
        snapshot.settings = settingsState
        snapshot.localSongs = localSongs
        snapshot.updatedAt = [queue, favorites, settingsState, localSongs]
            .compactMap { $0?.updatedAt }
            .max() ?? RemoteStateSnapshot.emptyDate
        return snapshot
    }

    /// 与 Dart 的 `_resolveUpdatedAt(raw, hasData:)` 等价：
    /// 有落盘时间就用它；没有但确实有数据就按「刚改过」算 `now`；都没数据就不出这一段。
    private func makeSubState(
        updatedAt: Date?,
        payload: [String: Any],
        hasData: Bool
    ) -> RemoteStateSnapshot.SubState? {
        if let updatedAt {
            return RemoteStateSnapshot.SubState(updatedAt: updatedAt, payload: payload)
        }
        guard hasData else { return nil }
        return RemoteStateSnapshot.SubState(updatedAt: Date(), payload: payload)
    }

    func persist(_ snapshot: RemoteStateSnapshot) {
        var local = localStore.load() ?? LocalStateStore.Snapshot(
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
        local.updatedAt = snapshot.updatedAt
        if let queue = snapshot.queue {
            local.queue = LocalStateStore.QueueState(
                updatedAt: queue.updatedAt,
                songs: Self.wrapSongs(queue.payload["songs"]),
                currentIndex: queue.payload["currentIndex"] as? Int,
                mode: queue.payload["mode"] as? String
            )
        }
        if let favorites = snapshot.favorites {
            local.favorites = LocalStateStore.FavoritesState(
                updatedAt: favorites.updatedAt,
                songs: Self.wrapSongs(favorites.payload["songs"])
            )
        }
        if let settings = snapshot.settings, let data = settings.payload["data"] as? [String: Any] {
            local.settings = LocalStateStore.SettingsSnapshot(
                updatedAt: settings.updatedAt,
                data: data.mapValues { AnyCodableValue.wrap($0) }
            )
            self.settings.apply(remote: data)
        }
        if let localSongs = snapshot.localSongs {
            local.localSongs = LocalStateStore.LocalSongsState(
                updatedAt: localSongs.updatedAt,
                songs: Self.wrapSongs(localSongs.payload["songs"])
            )
        }
        localStore.save(local)
        // Dart 侧收藏是由状态层监听存储键自动刷新的，这里要显式回灌，
        // 否则用云端较新数据合并后界面仍显示旧的。
        library.reloadFromDisk()
    }

    static func songPayload(_ song: Song) -> [String: Any] {
        var dict: [String: Any] = [
            "id": song.id,
            "name": song.name,
            "artist": song.artist,
            "album": song.album,
            "pic_id": song.picId,
            "url_id": song.urlId,
            "lyric_id": song.lyricId,
            "source": song.source,
        ]
        if let v = song.picUrl { dict["pic_url"] = v }
        if let v = song.mvId { dict["mv_id"] = v }
        if let v = song.mediaId { dict["media_id"] = v }
        if !song.altIds.isEmpty { dict["alt_ids"] = song.altIds }
        return dict
    }

    private static func wrapSongs(_ raw: Any?) -> [[String: AnyCodableValue]] {
        guard let array = raw as? [[String: Any]] else { return [] }
        return array.map { $0.mapValues { AnyCodableValue.wrap($0) } }
    }

    // MARK: - 状态

    private func markSuccess() {
        lastSyncedAt = Date()
        lastError = nil
        objectWillChange.send()
    }

    private func markFailure(_ error: Error) {
        // 与 Dart 端一致：去掉 `Exception: ` 前缀，只留可读信息。
        lastError = error.localizedDescription
        objectWillChange.send()
    }
}
