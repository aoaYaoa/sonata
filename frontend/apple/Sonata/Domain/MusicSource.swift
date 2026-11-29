import Foundation

/// 音源清单，逐项对应 `frontend/lib/domain/models/music_source.dart`。
enum MusicSource: String, CaseIterable, Identifiable {
    case netease, tencent, kugou, bilibili, youtube, jamendo

    var id: String { rawValue }

    var short: String {
        switch self {
        case .netease: return "网易云"
        case .tencent: return "QQ"
        case .kugou: return "酷狗"
        case .bilibili: return "B站"
        case .youtube: return "YouTube"
        case .jamendo: return "Jamendo"
        }
    }

    var full: String {
        switch self {
        case .netease: return "网易云音乐"
        case .tencent: return "QQ 音乐"
        case .kugou: return "酷狗音乐"
        case .bilibili: return "哔哩哔哩"
        case .youtube: return "YouTube"
        case .jamendo: return "Jamendo"
        }
    }

    /// 本地文件是一个伪音源（`'local'`），不在 `all` 里但会出现在歌曲的 `source` 上。
    static let localId = "local"

    static func shortLabel(_ id: String) -> String {
        if id == localId { return "本地" }
        return MusicSource(rawValue: id)?.short ?? id
    }

    static func fullLabel(_ id: String) -> String {
        if id == localId { return "本地文件" }
        return MusicSource(rawValue: id)?.full ?? id
    }
}

/// 音质档位，逐项对应 `frontend/lib/domain/models/playback_quality.dart`。
enum PlaybackQuality {
    static let tiers = ["128", "320", "flac"]
    static let auto = "auto"

    static func label(_ q: String) -> String {
        switch q {
        case auto: return "自动（最高可用）"
        case "128": return "标准 128kbps"
        case "320": return "高品质 320kbps"
        case "flac", "FLAC": return "无损 FLAC"
        default: return q
        }
    }

    static func badge(_ q: String) -> String {
        switch q {
        case "flac", "FLAC": return "FLAC"
        case "128", "320": return "\(q)K"
        default: return q
        }
    }

    /// QQ 与酷狗的档位不是自由切换的：必须上游给了对应档位的 key 才能选。
    static func available(for song: Song?) -> [String] {
        let strict = song?.source == "kugou" || song?.source == "tencent"
        guard strict, let song else { return [auto] + tiers }
        return [auto] + tiers.filter { song.altIds[$0] != nil }
    }
}
