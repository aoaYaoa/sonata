# Sonata SwiftUI 双端客户端迁移计划

> 执行方按任务顺序推进，用复选框记录实测结果。支持 Superpowers 的执行环境可使用 `superpowers:executing-plans`。每一阶段交付可构建的客户端和可复查的证据。

**目标**　交付 Sonata 的 iOS 和 macOS 原生客户端，保留两套播放页和主要使用流程，改善 Apple 设备上的界面交互与播放交接。

**架构**　在 `frontend/apple/` 增加一个支持 iOS 和 macOS 的 Xcode 工程，共享 SwiftUI 组件、数据模型、接口和播放逻辑，按平台适配导航、媒体会话、文件访问和系统控件。继续使用现有 Go API 与数据格式。Flutter 客户端作为功能和样式基线，也继续服务其他平台。

**技术栈**　Swift、SwiftUI、Foundation、URLSession、AVFoundation、MediaPlayer、Keychain、XCTest。首轮保留 iOS 15 和 macOS 12 的现有部署下限，用可用性检查渐进启用较新的系统组件。

**工作分支**　`feat/swiftui-apple-client`，起点 `3c95c4d`。仓库 `/Users/aay/自有项目/sonata`。

## 迁移边界与关键决策

- 双端用各自的原生界面外壳。iPhone 保持底栏、迷你播放器和全屏播放页。Mac 使用侧栏、可缩放窗口、快捷键和共享播放状态。
- 保留现有横向封面与黑胶两种样式、歌词切换、封面取色、迷你播放器、动态队列标记、音质选择和按需弹出队列。频谱从此次功能验收清单中排除。
- 继续使用客户端配置中的 API 地址、认证和现有接口。代码改动范围为 `frontend/` 及迁移文档。用本地模拟、测试账号或经确认的测试服务验证写入和同步。
- 开发版建议使用 `com.uonoe.solara.swiftui`，与目前手机上的 Flutter 版并存。正式版本的身份、签名和旧数据迁移由任务 6 验证后确定。现有 iOS ID 是 `com.uonoe.solara`，macOS ID 是 `com.example.solaraFlutter`，两端分别核对签名及数据位置。
- 界面共享设计令牌和视图组件，页面布局按尺寸与平台自适应。先保存现版截图作为对照，新增的系统弹层、手势和快捷键以各端原生习惯为准。

## 代码落点

| 路径 | 职责 |
|---|---|
| `frontend/apple/Sonata.xcodeproj` | 双端 App、共享方案 `Sonata`、单元测试目标与 `SonataUITests` |
| `frontend/apple/Sonata/App/` | `SonataApp.swift`、`RootView.swift`、`AppEnvironment.swift`，应用状态装配与平台导航 |
| `frontend/apple/Sonata/Core/Networking/` | `APIClient.swift`、`SessionStore.swift`，请求、认证与凭据恢复 |
| `frontend/apple/Sonata/Core/Playback/` | `PlaybackEngine.swift`、`QueuePlayerEngine.swift`、`PlaybackStore.swift`，播放队列和播放状态 |
| `frontend/apple/Sonata/Core/Persistence/` | `LocalStateStore.swift`、`SyncService.swift`、`LegacyImport.swift` |
| `frontend/apple/Sonata/Domain/` | 歌曲、音质、歌词、榜单和同步数据类型 |
| `frontend/apple/Sonata/Features/` | 搜索、发现、播放页、迷你播放器、资料库与设置 |
| `frontend/apple/Sonata/Platform/` | `NowPlayingBridge.swift`、`LocalFileAccess.swift`，平台会话、系统事件与文件访问 |
| `frontend/apple/SonataTests/Fixtures/` | 从现有 Dart 合同提取的脱敏 JSON、小音频样本与本地请求模拟 |
| `frontend/apple/README.md` | 双端构建、签名配置、手工验收记录和数据迁移说明 |

## 任务 0　建立功能基线与双端工程

- [ ] 确认当前分支和干净的源代码基线。把 `git status --short --branch`、`xcodebuild -version`、`xcrun simctl list runtimes`、可用签名设备记入执行记录。目前 Xcode 为 27.2，编写本计划时未发现已安装的 iOS 模拟器运行时。
- [ ] 对照 `frontend/lib/presentation/`、`frontend/lib/domain/state/` 和 `frontend/test/`，记录首页与发现、搜索、播放、队列、歌词、音质、收藏、自建歌单、历史、本地导入、下载、设置、睡眠定时、已有均衡器和 MV 入口。每项标明双端首轮验收或需单独确认的现有能力，避免漏迁。
- [ ] 用现有可运行版本截取两套播放页、歌词页、队列弹层、迷你播放器和主要页面。固定同一封面、同一歌曲与窗口大小作为复测输入。参考图能访问时先核对来源，采用现版实机界面作为可复现基线。
- [ ] 建立 `Sonata.xcodeproj`、共享 scheme 和测试目标。`RootView` 在 iPhone 显示标签导航，在 Mac 显示侧栏，同一 App 进程共享播放状态。较新的 `NavigationSplitView` 和系统弹层修饰符提供旧系统回退。
- [ ] 执行本计划末尾的 Mac 测试命令和 iOS 通用设备构建。分别确认导航骨架启动与工程通过 iOS 编译。

## 任务 1　打通登录、搜索与取流的 API 合同

**输入**　以 `frontend/lib/data/api/solara_api.dart`、`frontend/lib/data/solara_repository.dart`、`frontend/lib/services/auth_service.dart` 和 `frontend/lib/data/api/api_client.dart` 为准。

- [ ] 添加脱敏合同用例，覆盖登录成功、一次凭据刷新与重试、重试失败返回登录、搜索空结果、搜索错序返回、取流音质降级、媒体 ID 传递和代理 URL 编码。用 `URLProtocol` 验证请求方法、参数及 Bearer 头。
- [ ] 用 `URLComponents` 和 `Codable` 实现 `APIClient`、`SessionStore` 及资料库请求。覆盖 `/api/login`，`/proxy` 的搜索、音频、歌词、封面等请求，`/imgproxy`，以及 `/api/discover` 下的榜单与歌单接口。逐一比对接口参数、错误格式和原有音源能力。
- [ ] 把缓存的会话凭据放入 Keychain。并行请求共享一次刷新。提供现有登录页等效的凭据输入与失败反馈。发布配置以用户输入或受控配置为来源，诊断日志只记录请求类别和状态。
- [ ] 完成首条双端流程。登录 → 搜索 → 打开歌曲 → 获取有效音频地址 → 读取歌词与封面。搜索输入变更后取消旧任务并用请求代次丢弃迟到响应。

## 任务 2　播放引擎、预缓冲和系统交接

**输入**　对照 `frontend/lib/platform/just_audio_engine.dart`、`frontend/lib/services/player_controller.dart`、`frontend/lib/services/audio_handler.dart` 和 `frontend/test/player_controller_test.dart`。当前播放器提前解析后两首地址，切换时才加载单首音频。

- [ ] 给 `PlaybackStore` 注入可替换的播放器、时钟和取流服务。播放身份使用音源与歌曲 ID，任务身份另包含队列版本和所选档位。测试顺序、循环和随机模式、重复歌曲、跨音源同 ID、连点下一曲、正在预缓冲时换音质或删歌。
- [ ] 用 `AVQueuePlayer` 实现 `QueuePlayerEngine`。按当前曲及已确定的下一首填入 `AVPlayerItem`，按实际等待状态和缓冲区间观察网络预加载效果。队列状态按原生播放器的当前项回写。随机模式保留当次已经准备的下一首，队列或音质变化后废弃过期预备项。
- [ ] 给失效播放地址、加载失败和不可缓冲的流提供可观察的回退路径。直链失效最多重新取流一次，连续失败显示可重试状态，当前曲停止或用户换歌后丢弃旧操作。控制预备项目数，确保弱网下当前曲有优先带宽。
- [ ] 在 iOS 配置后台音频和 `AVAudioSession`，在两端按可用性接入系统媒体信息与播放命令。验证锁屏、耳机按钮、蓝牙断连、系统中断恢复，以及自动切歌后封面、时长、进度与歌曲一致。用户主动暂停后保持暂停状态。
- [ ] 用相同歌曲和网络比较 Flutter 与 SwiftUI 的自然切歌间隔。普通 MP3、FLAC、代理流各测至少 5 次，记录样本、中位数、失败次数及锁屏结果。用录音比较实际出声间隔，播放器事件日志用于定位准备、排队和切换耗时。记录弱网下的缓冲表现与会话稳定性。

## 任务 3　迁移两个播放页与迷你播放器

- [ ] 建立跨端共用的播放页颜色、控件间距和文字样式。颜色来自当前封面，无封面或取图失败时用中性音符占位。更新封面后，已经打开的队列、音质和「更多」弹层跟随颜色变化。
- [ ] 迁移横向封面和黑胶布局，保持居中的歌曲与歌词切换、靠近系统安全区的播放按钮、播放期间旋转的唱片和可见唱臂。播放样式设置本地持久化。歌词高亮、点击定位、拖动进度、播放模式和切音质均以共享播放状态驱动。
- [ ] 合并重复入口并保持原有音质入口。更多操作进入「更多」，队列在两种样式从同一按需入口弹出。当前歌曲显示播放动画。迷你播放器包含旋转封面、上一曲、播放或暂停、下一曲及打开详情的入口。
- [ ] 验收 iPhone 手势、底部安全区、动态字体、旁白与减弱动态效果，以及 Mac 窄窗、宽窗、键盘焦点和窗口缩放。同一页面核对浅色、深色、缺封面和当前歌曲切换四组截图。UI 测试覆盖样式切换、歌词跳转、队列和音质入口。

## 任务 4　迁移其余页面、资料库与文件操作

- [ ] 迁移发现、搜索、歌单与榜单详情、收藏、自建歌单、历史和设置。沿用现有歌曲身份和排序规则，保留音源切换、音质、播放速度、睡眠定时与版本显示。播放模式变更沿用任务 2 的预备项更新逻辑。
- [ ] 迁移本地音乐导入、现有列表导入导出及下载。对照 `local_music_service.dart`、`download_service.dart` 和 `import_export_service.dart`。iOS 使用文件选择与可持久化的沙盒文件，macOS 使用文件面板与安全作用域书签。验证重启后打开文件、取消选择、文件已移动和同名文件。
- [ ] 根据任务 0 的功能清单补齐可用的 MV 和均衡器入口。按平台能力对不可用的格式或操作显示明确状态。Mac 实现层内处理菜单与常用播放快捷键，验证快捷键焦点和同步更新的迷你播放条。
- [ ] 从首页或侧栏逐条走查。发现 → 歌单 → 播放、搜索 → 加队列、收藏 → 重启恢复、导入 → 重启播放、设置 → 修改音质 → 下一首按新档位准备。

## 任务 5　同步和本地持久化兼容

- [ ] 对照 `frontend/lib/services/remote_storage_service.dart`、`remote_state_models.dart`、`sync_controller.dart` 和 `persistent_state_service.dart`。使用 `/api/storage` 的 `solara_state`，沿用现有 JSON 字段、`d1Available` 的含义及按子状态 `updatedAt` 合并的规则。
- [ ] 用现有版本导出的脱敏样本验证 Swift 反序列化和回写格式。测试离线编辑后恢复网络、云端较新、本机较新、时间戳相同、云端为空、D1 不可用、损坏数据和同步顺序倒置。只将已完整加载、合并有效的状态写回，保留设备本地文件的访问权限和设备路径处理。
- [ ] 本地存储版本化，测试队列位置、播放模式、收藏、历史、歌单、质量和两种播放样式重启后恢复。用测试账号做 Flutter 写入 → SwiftUI 读取 → SwiftUI 更新 → Flutter 读取的往返验证。

## 任务 6　双端验收与替换评估

- [ ] 在安装旧版的迁移测试环境确认开发版可并存。为正式版验证历史数据迁移路径。平台、签名及容器允许时单次读取兼容键，现有导出和云同步作为其他情况的迁移路径；验证迁移幂等、数据损坏时回退、离线容器中的本地歌曲可访问。使用测试数据覆盖签名变化或 Bundle ID 变化的场景。
- [ ] 汇总 macOS 启动、iPhone 真机签名安装与启动、两端核心流程、视觉对照、音频性能样本及锁屏验证。当前能构建通用 iOS 设备产物，设备不可用时把真机验收标成待测。
- [ ] 在 `frontend/apple/README.md` 更新安装、测试、签名、迁移、回退方法。阶段验收完成后汇报可用能力、已验证机型和待确认事项，为正式替换提供依据。

## 推荐验证命令

在仓库根目录运行。

```bash
git status --short --branch
git diff --exit-code 3c95c4d -- backend/
xcodebuild -list -project frontend/apple/Sonata.xcodeproj
xcodebuild -project frontend/apple/Sonata.xcodeproj -scheme Sonata -destination 'platform=macOS' test
xcodebuild -project frontend/apple/Sonata.xcodeproj -scheme Sonata -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcrun simctl list runtimes
xcrun devicectl list devices
```

已安装模拟器运行时时，用 `xcodebuild -showdestinations` 查找可用目标并以实际 ID 运行 iOS XCTest。真机用开发签名构建，以开发版 Bundle ID 验证安装、启动及锁屏媒体控制。保留命令结果、测试数量和具体失败项，按构建、启动、功能验收三个层级汇报。
