# Sonata Apple 客户端功能基线（任务 0）

> 对照源码：`frontend/lib/presentation/`、`frontend/lib/domain/state/`、`frontend/lib/services/`、`frontend/lib/test/`。
> 结论列说明：**首轮**＝本轮双端必须交付；**确认**＝需要单独确认后才纳入；**排除**＝本轮不做。

## 1. 导航骨架

| Flutter 现状 | 来源 | iOS 首轮 | macOS 首轮 |
|---|---|---|---|
| 底部三标签：`首页` / `发现` / `我的` + 迷你播放条 | `frontend/lib/presentation/home/home_screen.dart`（`HomeScreen`） | 底栏 `TabView` | 侧栏 `NavigationSplitView` |
| 设置入口（从「我的」进入） | `frontend/lib/presentation/settings/settings_screen.dart`（`SettingsScreen`） | 首轮 | 首轮 |
| 全屏播放页（从迷你播放条上滑） | `frontend/lib/presentation/now_playing/now_playing_screen.dart`（`NowPlayingScreen`, 1137 行） | 首轮 | 首轮（独立窗口 pane 或 sheet 二选一，任务 3 定） |
| 登录页 | `frontend/lib/presentation/login/login_screen.dart`（`LoginScreen`） | 首轮 | 首轮 |

## 2. 功能清单与双端验收归属

| 功能 | Flutter 落点 | 首轮 | 备注 |
|---|---|---|---|
| 首页音乐厅（推荐/分类） | `presentation/home/home_screen.dart`、`domain/state/home_music_hall_state.dart` | 双端 | — |
| 发现：榜单列表 | `presentation/discover/discover_screen.dart`、`domain/state/discover_state.dart` | 双端 | — |
| 发现：全部榜单 | `presentation/discover/all_leaderboards_screen.dart`（219 行） | 双端 | — |
| 发现：榜单详情 | `presentation/discover/leaderboard_detail_screen.dart`（279 行） | 双端 | — |
| 发现：歌单详情 | `presentation/discover/song_list_detail_screen.dart`（310 行） | 双端 | — |
| 搜索（多音源、分页、代次丢弃） | `presentation/search/search_panel.dart`（924 行）、`domain/state/search_state.dart` | 双端 | 任务 1 落地请求代次 |
| 播放队列（弹层、拖拽排序、清空） | `presentation/queue/queue_panel.dart`（238 行）、`domain/state/queue_state.dart` | 双端 | 拖拽在 iOS 用 `onMove`，macOS 用列表排序 |
| 收藏 | `presentation/favorites/favorites_panel.dart`、`domain/state/favorites_state.dart` | 双端 | — |
| 自建歌单 | `presentation/playlist/playlist_screen.dart`、`add_to_playlist_sheet.dart`、`domain/state/playlist_state.dart` | 双端 | — |
| 播放历史 | `presentation/history/history_screen.dart`、`history_panel.dart`、`domain/state/history_state.dart` | 双端 | — |
| 本地音乐导入 | `presentation/local/local_songs_panel.dart`、`services/local_music_service.dart` | 双端 | 任务 4；iOS 沙盒文件、macOS 安全作用域书签 |
| 列表导入/导出 | `services/import_export_service.dart` | 双端 | 任务 4 |
| 下载 | `services/download_service.dart` | 双端 | 任务 4 |
| 设置：音源、音质、主题、调试、版本 | `presentation/settings/settings_screen.dart`（906 行） | 双端 | — |
| 睡眠定时 | `services/sleep_timer_service.dart`、设置页 `定时关闭`（15/30/45 分钟、1/1.5/2 小时） | 双端 | — |
| 均衡器 | `services/eq_service.dart`、播放页「音效」`flat` 预设 | 确认 | 首轮仅保留入口与不可用状态提示 |
| MV 播放 | `presentation/now_playing/mv_player_screen.dart`（638 行） | 确认 | 首轮保留入口，播放按平台能力 |
| 歌词 | `services/lyric_parser.dart`、播放页「歌词」切换 | 双端 | — |
| 音质档位 | `domain/models/playback_quality.dart`（`auto`/`128`/`320`/`flac`） | 双端 | — |
| 两种播放页样式（横向封面 / 黑胶） | `presentation/now_playing/now_playing_artwork.dart`、设置「播放页样式」 | 双端 | — |
| 封面取色 | `presentation/now_playing/now_playing_theme.dart`、`palette_generator` | 双端 | Swift 用 `CIAreaAverage`/`vImage` 等效实现 |
| 迷你播放器 | `presentation/player/player_bar.dart`（358 行） | 双端 | — |
| 音源选择器 | `presentation/widgets/source_picker.dart` | 双端 | — |
| 调试控制台（手势触发） | `presentation/debug/debug_console.dart`、`services/debug_log_bus.dart` | 双端 | — |
| **音乐频谱** | `presentation/now_playing/now_playing_spectrum.dart`（171 行） | **排除** | 用户明确排除 |
| Cookie 管理（B站/YouTube） | `services/cookie_service.dart`、设置页「Cookie 管理」 | 确认 | 首轮保留入口，上传流程按需 |

## 3. 状态层对照（Swift 端要一一对应）

| Flutter `domain/state/` | Swift 对等物 |
|---|---|
| `player_state.dart` | `PlaybackStore` 的 `PlaybackState` |
| `queue_state.dart` | `PlaybackStore.queue` + `QueueMode` |
| `search_state.dart` | `SearchModel` |
| `discover_state.dart` | `DiscoverModel` |
| `home_music_hall_state.dart` | `HomeModel` |
| `favorites_state.dart` | `LibraryStore.favorites` |
| `playlist_state.dart` | `LibraryStore.playlists` |
| `history_state.dart` | `LibraryStore.history` |
| `local_songs_state.dart` | `LibraryStore.localSongs` |
| `settings_state.dart` | `SettingsStore`（默认值照抄：`playbackQuality:auto`、`volume:1.0`、`searchSource:netease`、`discoverSource:netease`、`debugMode:false`、`themeMode:system`、`eqPreset:flat`、`playbackSpeed:1.0`） |

## 4. 服务层对照

| Flutter `services/` | Swift 对等物 | 任务 |
|---|---|---|
| `app_config.dart` | `AppConfig`（`baseUrl = https://solara.uonoe.com`） | 1 |
| `auth_service.dart` | `SessionStore`（Keychain） | 1 |
| `player_controller.dart` | `PlaybackStore` + `PlaybackEngine` | 2 |
| `audio_handler.dart` | `NowPlayingBridge`（MediaPlayer / MPNowPlayingInfoCenter） | 2 |
| `lyric_parser.dart` | `LyricParser` | 3 |
| `persistent_state_service.dart` | `LocalStateStore` | 5 |
| `remote_state_models.dart` | `RemoteStateSnapshot` | 5 |
| `remote_storage_service.dart` | `SyncService` 的远端调用 | 5 |
| `sync_controller.dart` | `SyncService`（800ms debounce、按子状态 `updatedAt` 合并） | 5 |
| `storage_service.dart` | `LocalStateStore` 底层 | 5 |
| `local_music_service.dart` / `download_service.dart` / `import_export_service.dart` | `LocalFileAccess` | 4 |
| `eq_service.dart` / `sleep_timer_service.dart` / `cookie_service.dart` | 各自 | 4（eq 仅入口） |

## 5. 截图基线

计划要求「用现有可运行版本截取两套播放页、歌词页、队列弹层、迷你播放器和主要页面」。实测条件：

- `xcrun simctl list runtimes` 为空 → **无 iOS 模拟器可用**。
- iOS 真机：`xcrun devicectl list devices` 无已连接设备（见下）。
- macOS 端：`flutter run -d macos` 可尝试，但需要 Flutter 3.47.6 且工程能编译；本轮改动范围限定 `frontend/apple/`，不重建 Flutter macos 产物。

→ **Ruling**：截图基线以**现有 Flutter 源码的布局与设计令牌**为可复现依据（`frontend/lib/app/theme.dart` 的颜色/圆角、`now_playing_screen.dart` 的结构），并在 `frontend/apple/README.md` 记录「实机截图待有设备时补」。这是计划任务 0 第 3 条允许的降级路径（「参考图能访问时先核对来源」）。
