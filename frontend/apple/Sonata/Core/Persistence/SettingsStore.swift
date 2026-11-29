import Foundation
import SwiftUI

/// 主题与播放设置，对应 `frontend/lib/domain/state/settings_state.dart`。
/// 默认值与 Flutter 端逐项一致，避免首启观感不同。
@MainActor
final class SettingsStore: ObservableObject {
    enum ThemeMode: String, CaseIterable, Identifiable {
        case light, dark, system
        var id: String { rawValue }
        var label: String {
            switch self {
            case .light: return "浅色"
            case .dark: return "深色"
            case .system: return "跟随系统"
            }
        }
    }

    enum PlayerLayout: String, CaseIterable, Identifiable {
        case horizontal = "horizontal"
        case vinyl = "vinyl"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .horizontal: return "横向封面"
            case .vinyl: return "黑胶"
            }
        }
    }

    @AppStorage("settings.playbackQuality") var playbackQuality: String = "auto"
    @AppStorage("settings.volume") var volume: Double = 1.0
    @AppStorage("settings.searchSource") private var storedSearchSource: String?
    @AppStorage("settings.discoverSource") private var legacyDiscoverSource: String?
    @AppStorage("settings.debugMode") var debugMode: Bool = false
    @AppStorage("settings.themeMode") var themeModeRaw: String = ThemeMode.system.rawValue
    @AppStorage("settings.eqPreset") var eqPreset: String = "flat"
    @AppStorage("settings.playbackSpeed") var playbackSpeed: Double = 1.0
    @AppStorage("settings.playerLayout") var playerLayoutRaw: String = PlayerLayout.horizontal.rawValue
    @AppStorage("settings.lastSource") var lastSource: String = "netease"

    var searchSource: String {
        get {
            Self.validSource(storedSearchSource) ?? Self.validSource(legacyDiscoverSource) ?? MusicSource.netease.rawValue
        }
        set {
            guard let source = Self.validSource(newValue), source != searchSource else { return }
            objectWillChange.send()
            storedSearchSource = source
        }
    }

    private static func validSource(_ rawValue: String?) -> String? {
        rawValue.flatMap(MusicSource.init(rawValue:))?.rawValue
    }

    var themeMode: ThemeMode {
        get { ThemeMode(rawValue: themeModeRaw) ?? .system }
        set { themeModeRaw = newValue.rawValue; objectWillChange.send() }
    }

    var playerLayout: PlayerLayout {
        get { PlayerLayout(rawValue: playerLayoutRaw) ?? .horizontal }
        set { playerLayoutRaw = newValue.rawValue; objectWillChange.send() }
    }

    var colorSchemeOverride: ColorScheme? {
        switch themeMode {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    /// 音量与倍速都要 clamp，与 Dart 端 setter 一致。
    func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
    }

    func setPlaybackSpeed(_ value: Double) {
        playbackSpeed = min(max(value, 0.25), 2.0)
    }

    /// 供设置页直接改，触发持久化与界面刷新。
    func set(quality: String) {
        playbackQuality = quality
    }

    /// 测试用：把 @AppStorage 那一批键全部清回默认值。
    static func resetForTesting() {
        let keys = [
            "settings.playbackQuality", "settings.volume", "settings.searchSource",
            "settings.discoverSource", "settings.debugMode", "settings.themeMode",
            "settings.eqPreset", "settings.playbackSpeed", "settings.playerLayout",
            "settings.lastSource",
        ]
        let defaults = UserDefaults.standard
        keys.forEach { defaults.removeObject(forKey: $0) }
    }

    func asRemoteDictionary() -> [String: Any] {
        [
            "playbackQuality": playbackQuality,
            "volume": volume,
            "searchSource": searchSource,
            "discoverSource": searchSource,
            "debugMode": debugMode,
            "themeMode": themeModeRaw,
            "eqPreset": eqPreset,
            "playbackSpeed": playbackSpeed,
            "playerLayout": playerLayoutRaw,
        ]
    }

    func apply(remote: [String: Any]) {
        if let v = remote["playbackQuality"] as? String { playbackQuality = v }
        if let v = remote["volume"] as? Double { volume = v }
        if let source = Self.validSource(remote["searchSource"] as? String)
            ?? Self.validSource(remote["discoverSource"] as? String) {
            searchSource = source
        }
        if let v = remote["debugMode"] as? Bool { debugMode = v }
        if let v = remote["themeMode"] as? String, ThemeMode(rawValue: v) != nil { themeModeRaw = v }
        if let v = remote["eqPreset"] as? String { eqPreset = v }
        if let v = remote["playbackSpeed"] as? Double {
            playbackSpeed = min(max(v, 0.25), 2.0)
        }
        if let v = remote["playerLayout"] as? String, PlayerLayout(rawValue: v) != nil {
            playerLayoutRaw = v
        }
        objectWillChange.send()
    }
}
