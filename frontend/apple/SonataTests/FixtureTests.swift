import XCTest
@testable import Sonata

/// 用 `Fixtures/` 里的脱敏样本验证反序列化与回写格式。
///
/// 样本来自现有 Flutter 端真实的响应形状（字段名、可选字段的有无、
/// 单元素数组包裹、裸字符串），所以这批用例同时是「两个客户端读得懂同一份数据」的证明。
@MainActor
final class FixtureTests: XCTestCase {
    // MARK: - 歌曲

    func testSongFixturesDecodeWithDartSemantics() throws {
        let songs = try decode([Song].self, from: "songs-sanitized")

        XCTAssertEqual(songs.count, 4)
        XCTAssertEqual(songs[0].identity, "netease:186016")
        XCTAssertEqual(songs[0].altIds["flac"], "186016")
        XCTAssertEqual(songs[1].mediaId, "003OUlho2HcRHC_mid")
        XCTAssertEqual(songs[1].altId(for: "128"), "M500001abc", "腾讯要用 alt 表的 id")
        XCTAssertEqual(songs[2].mvId, "BV1xx411c7mD")
        XCTAssertNil(songs[3].picUrl, "空字段不出现时保持 nil")
        XCTAssertEqual(songs[3].source, "local")
    }

    func testSongRoundTripsWithoutLosingFields() throws {
        let songs = try decode([Song].self, from: "songs-sanitized")
        let data = try JSONEncoder().encode(songs)
        let again = try JSONDecoder().decode([Song].self, from: data)

        XCTAssertEqual(songs, again, "编码再解码要完全等价")
        // 可选字段为空时不该写成 null，Flutter 端 `if (x != null)` 才不会误判。
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("\"media_id\":null"))
    }

    // MARK: - 取流

    func testStreamResponseShapesAllDecode() throws {
        let json = try loadJSON("stream-responses")

        let direct = StreamInfo.from(json: json["direct"] as! [String: Any])
        XCTAssertEqual(direct.quality, "320")
        XCTAssertEqual(direct.fileExtension, "mp3")
        XCTAssertFalse(direct.preview)

        let array = json["arrayWrapped"] as! [[String: Any]]
        XCTAssertTrue(StreamInfo.from(json: array[0]).preview)

        let nested = json["dataWrapped"] as! [String: Any]
        let inner = nested["data"] as! [String: Any]
        XCTAssertEqual(StreamInfo.from(json: inner).fileExtension, "flac")

        let bare = StreamInfo.from(url: json["bareString"] as! String)
        XCTAssertEqual(bare.fileExtension, "mp3", "没有 ext 也没有 flac 档位时按 mp3 处理")

        // 上游降档：请求 flac，回来是 320/mp3，界面必须按实际值显示。
        let downgraded = StreamInfo.from(json: json["downgraded"] as! [String: Any])
        XCTAssertEqual(downgraded.quality, "320")
        XCTAssertEqual(downgraded.fileExtension, "mp3")
    }

    // MARK: - 歌词

    func testLyricFixtureParses() throws {
        let raw = try loadText("lyric-lrc")
        let lines = LyricParser.parse(raw)

        XCTAssertEqual(lines.count, 5)
        XCTAssertEqual(lines[1].timeMs, 12_340)
        XCTAssertEqual(lines[4].timeMs, 85_999, "三位毫秒要按毫秒读，不是 999 秒")
        XCTAssertEqual(LyricParser.activeIndex(in: lines, at: 30), 2)
    }

    func testLyricSupportsKugouCRLFAndMixedLineEndings() {
        let raw = "[ti:中文歌名]\r\n[00:01.001]第一行\r\n[00:03.20]第二行\n[00:04.50]第三行\r[00:07.00]最后一行"
        let lines = LyricParser.parse(raw)

        XCTAssertEqual(lines.map(\.timeMs), [1_001, 3_200, 4_500, 7_000])
        XCTAssertEqual(lines.map(\.text), ["第一行", "第二行", "第三行", "最后一行"])
    }

    func testLyricActivatesAtTheExactTimestamp() {
        let lines = LyricParser.parse("[00:01.001]第一行\n[00:02.00]第二行")

        XCTAssertNil(LyricParser.activeIndex(in: lines, at: 1.000_999))
        XCTAssertEqual(LyricParser.activeIndex(in: lines, at: 1.001), 0)
        XCTAssertEqual(LyricParser.activeIndex(in: lines, at: 2), 1)
    }

    // MARK: - 搜索与发现

    func testSearchFixtureUnpacksDataArray() throws {
        let json = try loadJSON("search-response")
        let list = json["data"] as! [[String: Any]]

        let songs = list.compactMap { Song.from(json: $0) }
        XCTAssertEqual(songs.first?.name, "晴天")
    }

    func testDiscoverFixtureToleratesLegacyKeys() throws {
        let json = try loadJSON("discover")

        let rawBoards = json["leaderboards"] as! [[String: Any]]
        let boards = rawBoards.compactMap { LeaderboardItem.from(json: $0) }
        XCTAssertEqual(boards.count, 2, "两条榜单都要解析成功")
        XCTAssertEqual(boards[0].source, "netease")
        XCTAssertEqual(boards[1].id, "16", "bangId 要回落成 id")
        XCTAssertEqual(boards[1].coverUrl, "https://imge.kugou.com/board.jpg", "cover 要回落成 coverUrl")
        XCTAssertEqual(boards[1].source, "kw", "缺 source 时沿用旧默认值")

        let rawLists = json["songLists"] as! [[String: Any]]
        let lists = rawLists.compactMap { SongListItem.from(json: $0) }
        XCTAssertEqual(lists.count, 1)
        XCTAssertEqual(lists[0].author, "示例用户", "creator 要回落成 author")
        XCTAssertEqual(lists[0].playCount, 120_345, "play_count 要回落成 playCount")
        XCTAssertEqual(lists[0].description, "适合夜路", "desc 要回落成 description")
    }

    // MARK: - 云同步

    func testRemoteStateFixtureParsesAndMerges() throws {
        let json = try loadJSON("remote-state")
        let snapshot = RemoteStateSnapshot.from(json: json)

        XCTAssertEqual(snapshot.version, 1)
        let favoriteSongs = snapshot.favorites?.payload["songs"] as? [[String: Any]]
        XCTAssertEqual(favoriteSongs?.count, 1)
        let settingsData = snapshot.settings?.payload["data"] as? [String: Any]
        XCTAssertEqual(settingsData?.count, 9)
        XCTAssertEqual(settingsData?["playerLayout"] as? String, "vinyl")
        XCTAssertNotNil(snapshot.queue)
        XCTAssertNotNil(snapshot.localSongs)
        let localSongs = snapshot.localSongs?.payload["songs"] as? [Any]
        XCTAssertEqual(localSongs?.count, 0)

        // 用一份较旧的本机快照去合并：云端必须胜出。
        let older = RemoteStateSnapshot(
            version: 1,
            updatedAt: RemoteStateSnapshot.isoDate("2026-11-01T00:00:00.000Z")!
        )
        let merged = older.mergeWith(snapshot)
        XCTAssertEqual(merged.updatedAt, snapshot.updatedAt)
        XCTAssertEqual(merged.favorites?.updatedAt, snapshot.favorites?.updatedAt)
    }

    func testRemoteStateRoundTripsThroughJSON() throws {
        let json = try loadJSON("remote-state")
        let snapshot = RemoteStateSnapshot.from(json: json)
        let again = RemoteStateSnapshot.from(json: snapshot.toJSON())

        XCTAssertEqual(again.updatedAt, snapshot.updatedAt)
        XCTAssertEqual(again.favorites?.updatedAt, snapshot.favorites?.updatedAt)
        XCTAssertEqual(again.settings?.updatedAt, snapshot.settings?.updatedAt)
    }

    // MARK: - 载入

    private func fixtureURL(_ name: String, ext: String) throws -> URL {
        guard let url = Bundle(for: FixtureTests.self).url(forResource: name, withExtension: ext) else {
            throw InvalidResponseError(detail: "缺少夹具 \(name).\(ext)")
        }
        return url
    }

    private func loadJSON(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: try fixtureURL(name, ext: "json"))
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InvalidResponseError(detail: "夹具 \(name).json 不是对象")
        }
        return object
    }

    private func loadText(_ name: String) throws -> String {
        let data = try Data(contentsOf: try fixtureURL(name, ext: "txt"))
        return String(decoding: data, as: UTF8.self)
    }

    private func decode<T: Decodable>(_ type: T.Type, from name: String) throws -> T {
        let data = try Data(contentsOf: try fixtureURL(name, ext: "json"))
        return try JSONDecoder().decode(type, from: data)
    }
}
