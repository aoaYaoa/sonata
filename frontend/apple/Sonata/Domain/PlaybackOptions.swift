import SwiftUI

/// 音效预设，对应 `frontend/lib/services/eq_service.dart` 的 `EqService.presets`。
///
/// Apple 端没有 Android Equalizer，iOS 桌面也没有可用的系统级均衡器；
/// 这里保留预设清单与标签，让设置项与 Flutter 端一一对应，实际音频不做处理。
struct EqPreset: Identifiable, Hashable {
    let id: String
    let label: String
    let gains: [Double]

    static let presets: [EqPreset] = [
        EqPreset(id: "flat", label: "默认", gains: [0, 0, 0, 0, 0]),
        EqPreset(id: "pop", label: "流行", gains: [2, 1, -1, 1, 2]),
        EqPreset(id: "rock", label: "摇滚", gains: [4, 1, -2, 1, 4]),
        EqPreset(id: "vocal", label: "人声", gains: [-2, 2, 4, 2, -2]),
        EqPreset(id: "bass", label: "低音增强", gains: [6, 4, 0, -1, -2]),
        EqPreset(id: "soft", label: "轻音乐", gains: [-1, 2, 3, 2, 1])
    ]

    /// 首轮不接音频处理，这条文案在入口处如实告诉用户。
    static let availabilityNote = "当前平台暂不接入音频均衡，预设会随云同步保留。"

    static func find(_ id: String) -> EqPreset? {
        presets.first { $0.id == id }
    }
}

/// 播放页样式（横向封面 / 黑胶），复用 `SettingsStore.PlayerLayout`。
typealias PlayerLayout = SettingsStore.PlayerLayout

/// 播放速度档位，对应 `showSpeedPicker` 的 `speeds`。
enum PlaybackSpeedPreset {
    static let all: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    static func label(_ speed: Double) -> String {
        speed == 1.0 ? "正常 (1.0x)" : "\(formatted(speed))x"
    }

    static func formatted(_ speed: Double) -> String {
        if speed == speed.rounded() { return String(format: "%.1f", speed) }
        return String(format: "%g", speed)
    }
}
