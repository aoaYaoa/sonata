import Foundation
import SwiftUI

/// 应用装配点。与 Flutter 端的 Riverpod `ProviderScope` 等价：
/// 一个进程内只创建一次，所有页面共享同一份状态。
@MainActor
final class AppEnvironment: ObservableObject {
    let settings: SettingsStore
    let library: LibraryStore
    let playback: PlaybackStore
    let session: SessionStore
    let repository: SolaraRepository
    let client: APIClient
    let sync: SyncService
    let search: SearchModel
    let discover: DiscoverModel
    let cookies: CookieService
    let sleepTimer: SleepTimer
    /// 调试日志总线，设置里打开「调试模式」后显示。
    let logs = DebugLogBus.shared

    init(
        settings: SettingsStore,
        library: LibraryStore,
        playback: PlaybackStore,
        session: SessionStore,
        repository: SolaraRepository,
        client: APIClient,
        sync: SyncService,
        search: SearchModel,
        discover: DiscoverModel,
        cookies: CookieService,
        sleepTimer: SleepTimer
    ) {
        self.settings = settings
        self.library = library
        self.playback = playback
        self.session = session
        self.repository = repository
        self.client = client
        self.sync = sync
        self.search = search
        self.discover = discover
        self.cookies = cookies
        self.sleepTimer = sleepTimer
    }

    static func live() -> AppEnvironment {
        let settings = SettingsStore()
        let localStore = LocalStateStore()
        let library = LibraryStore(store: localStore)
        let accessProvision = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("com.uonoe.solara.swiftui.access-provision")
        let session = SessionStore(accessProvision: accessProvision)
        session.restore()
        let client = APIClient(baseURL: AppConfig.baseUrl, session: session)
        let repository = SolaraRepository(client: client)
        let engine = QueuePlayerEngine()
        let playback = PlaybackStore(
            engine: engine,
            library: library,
            settings: settings,
            resolver: StreamResolver(repository: repository),
            lyricProvider: RemoteLyricProvider(repository: repository),
            store: localStore,
            artworkRepository: repository
        )
        let sync = SyncService(
            client: client,
            localStore: localStore,
            library: library,
            settings: settings,
            playback: playback
        )
        let search = SearchModel(repository: repository, store: localStore)
        let discover = DiscoverModel(repository: repository)
        let cookies = CookieService(client: client)
        let sleepTimer = SleepTimer()
        sleepTimer.onExpired = { [weak playback] in playback?.pause() }

        session.onTokenExpired = { [weak session] in
            guard let session else { return false }
            return await session.relogin()
        }
        playback.persistHint = { [weak sync] in
            sync?.schedulePush()
        }
        library.onLibraryChanged = { [weak sync] in
            sync?.schedulePush()
        }
        // 播放状态变化也推一次云同步（Flutter 的 SyncController 同样盯着队列与收藏）。
        playback.onStatePersist = { [weak sync] in
            sync?.schedulePush()
        }
        // 从 Flutter 版留下的 `flutter.*` 键做一次性迁移（幂等，见 LegacyStateImporter）。
        // 必须排在 `scanLibrary()` 之前：迁移会把旧容器里的本地歌曲复制进新沙盒，
        // 之后的扫描才能把新文件名收进资料库。
        let migration = LegacyStateImporter.importIfNeeded(
            localStore: localStore,
            library: library,
            settings: settings
        )
        if migration.didAnything {
            DebugLogBus.shared.log(
                "迁移旧版本地状态：队列 \(migration.queueSongs) / 收藏 \(migration.favorites) / "
                + "歌单 \(migration.playlists) / 历史 \(migration.history) / 本地 \(migration.localSongs)"
            )
        }
        // 沙盒扫描是本地音乐的唯一真相：迁移复制进来的文件会在这里被收进来，
        // 旧快照里指向已消失容器的条目也就自然被丢掉。
        library.setLocalSongs(LocalFileAccess.scanLibrary())
        // 再恢复队列与上次播放位置。
        playback.restoreLocal()
        return AppEnvironment(
            settings: settings,
            library: library,
            playback: playback,
            session: session,
            repository: repository,
            client: client,
            sync: sync,
            search: search,
            discover: discover,
            cookies: cookies,
            sleepTimer: sleepTimer
        )
    }

    /// 启动后同步云端状态并补齐当前播放封面。
    func bootstrap() async {
        await sync.bootstrap()
        if session.isAuthed { playback.refreshArtwork() }
    }
}
