# 2026-11-29 · SwiftUI 歌词与播放时间轴

- 状态为完成，真机交互待复测。
- 涉及 [歌词解析](../../frontend/apple/Sonata/Core/Playback/LyricProvider.swift)和[播放页](../../frontend/apple/Sonata/Features/Player/NowPlayingScreen.swift)。

## 原因与预期行为

酷狗《25°C》的歌词使用 CRLF。Swift 将 CRLF 视为一个字符，按 LF 拆行会把多行内容并到同一时间标签下。以整数毫秒比较进度也会因浮点截断错过部分时间标签的边界。

## 实际结果与验证

- 按换行字符拆分 LRC，并将时间标签换为秒后与播放进度比较。打开歌词页时定位当前行，长句允许换行。
- 拖动进度条时预览目标时间，松手后执行跳转。切歌时忽略上一首的拖动结果。
- macOS 的 `xcodebuild test` 通过 73 项。新增用例覆盖混合换行和毫秒边界，改动前均复现失败。酷狗原始样本解析出 88 条独立时间行。
- iOS 签名构建通过，`devicectl` 确认 iPhone 14 Pro Max 已安装 `1.1.0 (26)`。设备锁屏挡住自动启动，真机上的歌词滚动和进度拖动待确认。
