import Foundation

/// 取流结果，对应 `frontend/lib/domain/models/stream_info.dart`。
struct StreamInfo: Equatable {
    var url: String
    var quality: String
    var bitrate: Int
    var ext: String
    var size: Int
    var preview: Bool

    init(
        url: String,
        quality: String = "",
        bitrate: Int = 0,
        ext: String = "",
        size: Int = 0,
        preview: Bool = false
    ) {
        self.url = url
        self.quality = quality
        self.bitrate = bitrate
        self.ext = ext
        self.size = size
        self.preview = preview
    }

    static func from(url: String) -> StreamInfo { StreamInfo(url: url) }

    static func from(json: [String: Any]) -> StreamInfo {
        StreamInfo(
            url: json["url"] as? String ?? "",
            quality: json["quality"] as? String ?? "",
            bitrate: intValue(json["bitrate"]),
            ext: json["ext"] as? String ?? "",
            size: intValue(json["size"]),
            preview: (json["preview"] as? Bool) ?? false
        )
    }

    /// 下载落盘时决定扩展名：上游给了 `ext` 就用，兜底按音质推断。
    var fileExtension: String {
        if !ext.isEmpty { return ext }
        if quality.lowercased() == "flac" { return "flac" }
        return "mp3"
    }

    var isPlayable: Bool { !url.isEmpty }

    private static func intValue(_ raw: Any?) -> Int {
        switch raw {
        case let i as Int: return i
        case let d as Double: return Int(d)
        case let s as String: return Int(s) ?? 0
        default: return 0
        }
    }
}

/// 一行歌词，对应 `frontend/lib/domain/models/lyric_line.dart`。
struct LyricLine: Codable, Hashable {
    var timeMs: Int
    var text: String

    var time: TimeInterval { Double(timeMs) / 1000 }
}

/// 榜单条目，对应 `frontend/lib/domain/models/discover.dart` 的 `LeaderboardItem`。
struct LeaderboardItem: Identifiable, Hashable {
    var id: String
    var name: String
    var coverUrl: String?
    var updateFrequency: String?
    var source: String
    var coverUrls: [String]

    init(
        id: String,
        name: String = "",
        coverUrl: String? = nil,
        updateFrequency: String? = nil,
        source: String = "kw",
        coverUrls: [String] = []
    ) {
        self.id = id
        self.name = name
        self.coverUrl = coverUrl
        self.updateFrequency = updateFrequency
        self.source = source
        self.coverUrls = coverUrls
    }

    /// 上游字段不统一：`id`/`bangId`、`coverUrl`/`cover` 都出现过。
    static func from(json: [String: Any]) -> LeaderboardItem? {
        guard let id = (json["id"] ?? json["bangId"]).map({ "\($0)" }), !id.isEmpty else { return nil }
        return LeaderboardItem(
            id: id,
            name: json["name"] as? String ?? "",
            coverUrl: json["coverUrl"] as? String ?? json["cover"] as? String,
            updateFrequency: json["updateFrequency"] as? String ?? json["update_frequency"] as? String,
            // 源码这里默认 'kw'（酷我），并不在 MusicSource 枚举里，保持原行为。
            source: json["source"] as? String ?? "kw",
            coverUrls: json["coverUrls"] as? [String] ?? []
        )
    }
}

/// 歌单/榜单卡片，对应 `SongListItem`。
struct SongListItem: Identifiable, Hashable {
    var id: String
    var name: String
    var author: String
    var coverUrl: String?
    var playCount: Int?
    var description: String?
    var source: String
    var coverUrls: [String]

    static func from(json: [String: Any]) -> SongListItem? {
        guard let id = (json["id"] ?? json["bangId"]).map({ "\($0)" }), !id.isEmpty else { return nil }
        let playCount: Int? = {
            if let i = json["playCount"] as? Int { return i }
            if let i = json["play_count"] as? Int { return i }
            if let s = json["playCount"] as? String { return Int(s) }
            return nil
        }()
        return SongListItem(
            id: id,
            name: json["name"] as? String ?? "",
            author: json["author"] as? String ?? json["creator"] as? String ?? "",
            coverUrl: json["coverUrl"] as? String ?? json["cover"] as? String ?? json["pic"] as? String,
            playCount: playCount,
            description: json["description"] as? String ?? json["desc"] as? String,
            source: json["source"] as? String ?? "kw",
            coverUrls: json["coverUrls"] as? [String] ?? []
        )
    }
}
