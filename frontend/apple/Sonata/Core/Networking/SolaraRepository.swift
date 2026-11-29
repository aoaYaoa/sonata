import Foundation
import ImageIO

/// 资料库层，逐方法对应 `frontend/lib/data/solara_repository.dart`。
@MainActor
final class SolaraRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    // MARK: - /proxy：搜索、取流、歌词、封面

    /// `GET /proxy?types=search&source=&name=&count=&pages=`
    func search(keyword: String, source: String, count: Int = 20, page: Int = 1) async throws -> [Song] {
        let result = try await client.get("/proxy", query: [
            "types": "search",
            "source": source,
            "name": keyword,
            "count": String(count),
            "pages": String(page),
        ])
        return parseSongList(result, source: source)
    }

    /// `GET /proxy?types=url&id=&source=&br=[&mid=]`
    /// 上游有三种响应形态：对象、单元素数组、裸 URL 字符串。
    func fetchStream(
        songId: String,
        source: String,
        quality: String,
        mediaId: String?
    ) async throws -> StreamInfo {
        var query: [String: String] = [
            "types": "url",
            "id": songId,
            "source": source,
            "br": quality,
        ]
        if let mediaId, !mediaId.isEmpty {
            query["mid"] = mediaId
        }
        let result = try await client.get("/proxy", query: query)
        guard (200..<300).contains(result.status) else {
            let message = (try? result.dictionary()["error"]) as? String
            throw InvalidResponseError(detail: message ?? "取流失败（\(result.status)）")
        }
        let object = try result.jsonObject()
        if let dict = object as? [String: Any] {
            // 新接口回 `{url, quality, bitrate, ext, size, preview}`；
            // 少数音源还会再包一层 `{success, data: {...}}`，两处都试。
            var payload = dict
            if dict["url"] == nil, let inner = dict["data"] as? [String: Any] {
                payload = inner
            }
            let info = StreamInfo.from(json: payload)
            guard info.isPlayable else {
                throw InvalidResponseError(detail: "取流响应缺少 url")
            }
            return info
        }
        if let array = object as? [Any], let first = array.first as? [String: Any] {
            let info = StreamInfo.from(json: first)
            guard info.isPlayable else {
                throw InvalidResponseError(detail: "取流响应缺少 url")
            }
            return info
        }
        if let raw = object as? String, raw.hasPrefix("http") {
            return StreamInfo.from(url: raw)
        }
        throw InvalidResponseError(detail: "Invalid stream response")
    }

    func fetchSongUrl(
        songId: String,
        source: String,
        quality: String,
        mediaId: String?
    ) async throws -> String {
        try await fetchStream(songId: songId, source: source, quality: quality, mediaId: mediaId).url
    }

    /// `GET /proxy?types=lyric&id=&source=`，返回 LRC 原文。
    func fetchLyric(songId: String, source: String) async throws -> String {
        let result = try await client.get("/proxy", query: [
            "types": "lyric",
            "id": songId,
            "source": source,
        ])
        if let dict = try? result.dictionary() {
            for key in ["lyric", "lrc", "text"] {
                if let text = dict[key] as? String { return text }
            }
            if let data = dict["data"] as? [String: Any] {
                for key in ["lyric", "lrc", "text"] {
                    if let text = data[key] as? String { return text }
                }
            }
        }
        if let raw = String(data: result.data, encoding: .utf8), raw.contains("[") {
            return raw
        }
        return ""
    }

    /// 封面代理地址（纯拼 URL，不发请求）。
    func buildPicProxyURL(picId: String, source: String, size: Int = 300) -> URL? {
        client.url(path: "/proxy", query: [
            "types": "pic",
            "id": picId,
            "source": source,
            "size": String(size),
        ])
    }

    /// `GET /imgproxy?url=` 之外的封面解析：优先拿上游直链。
    func fetchPicUrl(picId: String, source: String, size: Int = 300) async throws -> String {
        let result = try await client.get("/proxy", query: [
            "types": "pic",
            "id": picId,
            "source": source,
            "size": String(size),
        ])
        if let dict = try? result.dictionary(), let url = dict["url"] as? String, !url.isEmpty {
            return url
        }
        return buildPicProxyURL(picId: picId, source: source, size: size)?.absoluteString ?? ""
    }

    func fetchArtworkData(for song: Song, imageSession: URLSession = .shared) async throws -> Data? {
        func imageData(_ data: Data) -> Data? {
            guard let image = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetType(image) != nil, CGImageSourceGetCount(image) > 0 else { return nil }
            return data
        }

        func download(_ rawURL: String) async throws -> Data? {
            guard let url = URL(string: ImageProxy.proxyImageURL(rawURL, baseURL: client.baseURL)),
                  ["https", "http"].contains(url.scheme), url.host != nil else { return nil }
            let (data, response) = try await imageSession.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            return imageData(data)
        }

        if let direct = song.picUrl, let data = try? await download(direct) { return data }
        guard !song.picId.isEmpty, song.source != MusicSource.localId else { return nil }
        let response = try await client.get("/proxy", query: [
            "types": "pic", "id": song.picId, "source": song.source, "size": "300",
        ])
        guard (200..<300).contains(response.status) else { return nil }
        if let data = imageData(response.data) { return data }
        if let url = (try? response.dictionary()["url"]) as? String { return try await download(url) }
        if let url = (try? response.jsonObject()) as? String { return try await download(url) }
        return nil
    }

    /// `GET /proxy?types=mv&id=&source=`，响应形态比取流更杂。
    func fetchMvUrl(mvId: String, source: String) async throws -> String {
        let result = try await client.get("/proxy", query: [
            "types": "mv",
            "id": mvId,
            "source": source,
        ])
        let object = try result.jsonObject()
        if let raw = object as? String { return raw }
        if let dict = object as? [String: Any] {
            for key in ["url", "video"] {
                if let v = dict[key] as? String { return v }
            }
        }
        if let array = object as? [Any], let first = array.first {
            if let raw = first as? String { return raw }
            if let dict = first as? [String: Any] {
                for key in ["url", "video"] {
                    if let v = dict[key] as? String { return v }
                }
            }
        }
        return ""
    }

    // MARK: - /api/discover

    func fetchLeaderboardList(source: String, onlyAvailable: Bool = false) async throws -> [LeaderboardItem] {
        var query = ["source": source]
        if onlyAvailable { query["available"] = "1" }
        let result = try await client.get("/api/discover/leaderboard", query: query)
        guard (200..<300).contains(result.status) else {
            throw InvalidResponseError(detail: "榜单加载失败（\(result.status)）")
        }
        return unpackList(result).compactMap { LeaderboardItem.from(json: $0) }
    }

    func fetchLeaderboardCovers(id: String, source: String) async throws -> [String] {
        let result = try await client.get("/api/discover/leaderboard/\(id)/covers", query: ["source": source])
        let dict = try result.dictionary()
        if let covers = dict["coverUrls"] as? [String] { return covers }
        if let data = dict["data"] as? [String: Any], let covers = data["coverUrls"] as? [String] {
            return covers
        }
        return []
    }

    func fetchSongList(
        source: String,
        sort: String = "hot",
        tag: String = "",
        page: Int = 1,
        limit: Int = 30
    ) async throws -> [SongListItem] {
        var query = ["source": source, "sort": sort, "page": String(page), "limit": String(limit)]
        if !tag.isEmpty { query["tag"] = tag }
        let result = try await client.get("/api/discover/songlist", query: query)
        guard (200..<300).contains(result.status) else {
            throw InvalidResponseError(detail: "歌单加载失败（\(result.status)）")
        }
        return unpackList(result).compactMap { SongListItem.from(json: $0) }
    }

    func fetchLeaderboardDetail(
        id: String,
        source: String,
        page: Int = 1,
        limit: Int = 30
    ) async throws -> [Song] {
        let result = try await client.get("/api/discover/leaderboard/\(id)", query: [
            "source": source,
            "page": String(page),
            "limit": String(limit),
        ])
        return parseSongList(result, source: source)
    }

    func fetchSongListDetail(
        id: String,
        source: String,
        page: Int = 1,
        limit: Int = 30
    ) async throws -> [Song] {
        let result = try await client.get("/api/discover/songlist/\(id)", query: [
            "source": source,
            "page": String(page),
            "limit": String(limit),
        ])
        return parseSongList(result, source: source)
    }

    // MARK: - 解析辅助

    /// 歌单响应可能直接是数组，也可能包在 `data` / `songs` 里。
    private func parseSongList(_ result: HTTPResult, source: String) -> [Song] {
        unpackList(result).compactMap { payload in
            guard var song = Song.from(json: payload) else { return nil }
            if song.source.isEmpty { song.source = source }
            return song
        }
    }

    /// 把「数组 / `data` 数组 / `songs` 数组 / `data.songs` 数组」统一成 `[[String: Any]]`。
    private func unpackList(_ result: HTTPResult) -> [[String: Any]] {
        guard let object = try? result.jsonObject() else { return [] }
        if let array = object as? [Any] {
            return array.compactMap { $0 as? [String: Any] }
        }
        guard let dict = object as? [String: Any] else { return [] }
        if let array = dict["data"] as? [Any] {
            return array.compactMap { $0 as? [String: Any] }
        }
        if let array = dict["songs"] as? [Any] {
            return array.compactMap { $0 as? [String: Any] }
        }
        if let data = dict["data"] as? [String: Any], let array = data["songs"] as? [Any] {
            return array.compactMap { $0 as? [String: Any] }
        }
        return []
    }
}

extension Song {
    /// 容错解析：上游字段类型不稳定，缺字段按空串处理。
    static func from(json: [String: Any]) -> Song? {
        guard let id = (json["id"] ?? json["songmid"] ?? json["hash"]).map({ "\($0)" }), !id.isEmpty else {
            return nil
        }
        func text(_ keys: String...) -> String {
            for key in keys {
                if let v = json[key] as? String, !v.isEmpty { return v }
                if let v = json[key] as? Int { return String(v) }
            }
            return ""
        }
        func optional(_ keys: String...) -> String? {
            let v = text(keys.map { $0 }.first ?? "")
            for key in keys {
                if let s = json[key] as? String, !s.isEmpty { return s }
            }
            return v.isEmpty ? nil : v
        }
        var alt: [String: String] = [:]
        if let raw = json["alt_ids"] as? [String: Any] {
            for (k, v) in raw {
                if let s = v as? String, !s.isEmpty { alt[k] = s }
                else if let i = v as? Int { alt[k] = String(i) }
            }
        }
        return Song(
            id: id,
            name: text("name", "title", "songname"),
            artist: text("artist", "singer", "author"),
            album: text("album", "albumname"),
            picId: text("pic_id", "picId"),
            urlId: text("url_id", "urlId"),
            lyricId: text("lyric_id", "lyricId"),
            source: text("source"),
            picUrl: optional("pic_url", "picUrl"),
            mvId: optional("mv_id", "mvId"),
            mediaId: optional("media_id", "mediaId"),
            altIds: alt
        )
    }
}
