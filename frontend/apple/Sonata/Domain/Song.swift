import Foundation

/// 歌曲身份与字段，逐项对应 `frontend/lib/domain/models/song.dart`。
///
/// 关键约束（源码注释里的踩坑记录，迁移时不可丢）：
/// - QQ 音乐取流必须传 `mediaId`（上游字段叫 `media_mid`，与 `songmid` 不同），
///   用错会拿到 `result=101404`。
/// - 酷狗的音质由 `id`（hash）本身决定，`br` 参数无效，所以酷狗走
///   `altIds` 里按档位存的 hash。
struct Song: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var artist: String
    var album: String
    var picId: String
    var urlId: String
    var lyricId: String
    var source: String
    var picUrl: String?
    var mvId: String?
    var mediaId: String?
    var altIds: [String: String]

    enum CodingKeys: String, CodingKey {
        case id, name, artist, album, source
        case picId = "pic_id"
        case urlId = "url_id"
        case lyricId = "lyric_id"
        case picUrl = "pic_url"
        case mvId = "mv_id"
        case mediaId = "media_id"
        case altIds = "alt_ids"
    }

    init(
        id: String,
        name: String = "",
        artist: String = "",
        album: String = "",
        picId: String = "",
        urlId: String = "",
        lyricId: String = "",
        source: String = "",
        picUrl: String? = nil,
        mvId: String? = nil,
        mediaId: String? = nil,
        altIds: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.artist = artist
        self.album = album
        self.picId = picId
        self.urlId = urlId
        self.lyricId = lyricId
        self.source = source
        self.picUrl = picUrl
        self.mvId = mvId
        self.mediaId = mediaId
        self.altIds = altIds
    }

    /// 播放队列与「当前播放」用的稳定标识：同一首歌在不同音源下 ID 可能相同，
    /// 因此身份必须带上 `source`。
    var identity: String { "\(source):\(id)" }

    /// 从本地/云端 payload（`[String: Any]` 形态）还原。
    /// 与 `SyncService.songPayload` 一一对应，`LocalStateStore` 里存的就是这个形状。
    init?(payload: [String: AnyCodableValue]) {
        var dict: [String: Any] = [:]
        for (key, value) in payload { dict[key] = value.anyValue }
        self.init(json: dict)
    }

    /// 从 `[String: Any]` 还原，容错规则与 `from(json:)` 完全一致。
    init?(json: [String: Any]) {
        guard let decoded = Self.from(json: json) else { return nil }
        self = decoded
    }

    /// 某档位下需要额外传给上游的媒体标识（QQ 的 `media_mid`、酷狗的换档 hash）。
    func altId(for quality: String) -> String? {
        altIds[quality]
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.string(c, .id)
        name = Self.string(c, .name)
        artist = Self.string(c, .artist)
        album = Self.string(c, .album)
        picId = Self.string(c, .picId)
        urlId = Self.string(c, .urlId)
        lyricId = Self.string(c, .lyricId)
        source = Self.string(c, .source)
        picUrl = Self.optionalString(c, .picUrl)
        mvId = Self.optionalString(c, .mvId)
        // 空串按 null 处理，与 Dart 的 `_emptyToNull` 一致。
        mediaId = Self.optionalString(c, .mediaId)
        altIds = Self.parseAltIds(c)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(artist, forKey: .artist)
        try c.encode(album, forKey: .album)
        try c.encode(picId, forKey: .picId)
        try c.encode(urlId, forKey: .urlId)
        try c.encode(lyricId, forKey: .lyricId)
        try c.encode(source, forKey: .source)
        // 可选字段只在有值时输出，保持与 Dart `toJson` 的 `if (x != null)` 一致。
        if let picUrl { try c.encode(picUrl, forKey: .picUrl) }
        if let mvId { try c.encode(mvId, forKey: .mvId) }
        if let mediaId { try c.encode(mediaId, forKey: .mediaId) }
        if !altIds.isEmpty { try c.encode(altIds, forKey: .altIds) }
    }

    // MARK: - 解码辅助

    private static func string(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String {
        if let v: String = decode(c, key) { return v }
        if let v: Int = decode(c, key) { return String(v) }
        if let v: Double = decode(c, key) { return String(v) }
        return ""
    }

    private static func optionalString(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        guard let s: String = decode(c, key), !s.isEmpty else { return nil }
        return s
    }

    private static func parseAltIds(_ c: KeyedDecodingContainer<CodingKeys>) -> [String: String] {
        guard let raw: [String: FlexString] = decode(c, .altIds) else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in raw where !v.value.isEmpty {
            out[k] = v.value
        }
        return out
    }

    /// 统一「字段缺失 / 类型不符都当没有」的解码。
    private static func decode<T: Decodable>(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> T? {
        guard c.contains(key), !((try? c.decodeNil(forKey: key)) ?? true) else { return nil }
        return try? c.decode(T.self, forKey: key)
    }
}

/// 允许上游把数字写成字符串或数字，统一收敛成 String。
struct FlexString: Codable, Hashable {
    let value: String

    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if let s = try? single.decode(String.self) {
            value = s
        } else if let i = try? single.decode(Int.self) {
            value = String(i)
        } else if let d = try? single.decode(Double.self) {
            value = String(d)
        } else {
            value = ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var single = encoder.singleValueContainer()
        try single.encode(value)
    }
}
