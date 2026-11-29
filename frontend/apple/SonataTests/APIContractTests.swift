import XCTest
@testable import Sonata

/// 任务 1 的 API 合同测试：用 `URLProtocol` 拦截请求，不触网。
///
/// 覆盖计划里点名的八项：登录成功、一次凭据刷新与重试、重试失败返回登录、
/// 搜索空结果、搜索错序返回、取流音质降级、媒体 ID 传递、代理 URL 编码。
@MainActor
final class APIContractTests: XCTestCase {
    private var session: SessionStore!
    private var client: APIClient!
    private var repository: SolaraRepository!

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
        session = SessionStore(loginSession: MockURLProtocol.session())
        client = APIClient(
            baseURL: "https://example.test",
            session: session,
            configuration: {
                let config = URLSessionConfiguration.ephemeral
                config.protocolClasses = [MockURLProtocol.self]
                return config
            }()
        )
        repository = SolaraRepository(client: client)
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        session = nil
        client = nil
        repository = nil
        try await super.tearDown()
    }

    // MARK: - 1. 登录成功

    func testSearchSuppliesRequestedSourceWhenUpstreamOmitsIt() async throws {
        MockURLProtocol.handler = { _ in
            .stub(MockURLProtocol.Stub(json: [["id": "12", "name": "测试歌曲"]]))
        }
        let songs = try await repository.search(keyword: "测试", source: "kugou")
        XCTAssertEqual(songs.first?.source, "kugou")
    }

    func testQQArtworkUsesCoverURLFromSearchResult() async throws {
        let coverURL = "https://y.gtimg.cn/music/photo_new/T002R300x300M000album.jpg"
        let cover = Self.coverFixture
        MockURLProtocol.handler = { request in
            if request.query["types"] == "search" {
                return .stub(.init(json: [["id": "song", "pic_id": "album", "pic_url": coverURL]]))
            }
            XCTAssertEqual(request.path, "/imgproxy")
            XCTAssertEqual(request.query["url"], coverURL)
            XCTAssertNil(request.authorization)
            return .stub(.init(body: cover, headers: ["Content-Type": "image/png"]))
        }

        let songs = try await repository.search(keyword: "测试", source: "tencent")
        let song = try XCTUnwrap(songs.first)
        let artwork = try await repository.fetchArtworkData(for: song, imageSession: MockURLProtocol.session())

        XCTAssertEqual(artwork, cover)
        XCTAssertEqual(MockURLProtocol.recorded.count, 2)
    }

    func testInvalidDirectQQArtworkFallsBackToAuthenticatedPictureLookup() async throws {
        let invalidCoverURL = "https://y.gtimg.cn/missing.jpg"
        let resolvedCoverURL = "https://y.gtimg.cn/music/photo_new/T002R300x300M000album.jpg"
        let cover = Self.coverFixture
        session.adopt(token: "cover-token")
        MockURLProtocol.handler = { request in
            if request.path == "/proxy" {
                XCTAssertEqual(request.query["types"], "pic")
                XCTAssertEqual(request.query["id"], "album")
                XCTAssertEqual(request.query["source"], "tencent")
                XCTAssertEqual(request.authorization, "Bearer cover-token")
                return .stub(.init(json: ["url": resolvedCoverURL]))
            }
            XCTAssertEqual(request.path, "/imgproxy")
            if request.query["url"] == invalidCoverURL {
                return .stub(.init(status: 200, raw: "<html>Image unavailable</html>", headers: ["Content-Type": "text/html"]))
            }
            XCTAssertEqual(request.query["url"], resolvedCoverURL)
            return .stub(.init(body: cover, headers: ["Content-Type": "image/png"]))
        }

        let song = Song(id: "song", picId: "album", source: "tencent", picUrl: invalidCoverURL)
        let artwork = try await repository.fetchArtworkData(for: song, imageSession: MockURLProtocol.session())

        XCTAssertEqual(artwork, cover)
        XCTAssertEqual(MockURLProtocol.recorded.map(\.path), ["/imgproxy", "/proxy", "/imgproxy"])
    }

    private static let coverFixture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jSioAAAAASUVORK5CYII=")!

    func testLoginSuccessStoresToken() async throws {
        MockURLProtocol.handler = { record in
            XCTAssertEqual(record.method, "POST")
            XCTAssertEqual(record.path, "/api/login")
            XCTAssertEqual(record.jsonBody()["password"] as? String, "s3cret-pass")
            return .stub(MockURLProtocol.Stub(json: [
                "success": true,
                "data": ["token": "token-abc"],
            ]))
        }

        let ok = await session.login(password: "s3cret-pass")

        XCTAssertTrue(ok)
        XCTAssertTrue(session.isAuthed)
        XCTAssertEqual(session.token, "token-abc")
        XCTAssertNil(session.lastError)
    }

    func testLoginRejectsWrongPassword() async throws {
        MockURLProtocol.handler = { _ in
            .stub(MockURLProtocol.Stub(json: ["success": false, "message": "口令错误"]))
        }

        let ok = await session.login(password: "wrong")

        XCTAssertFalse(ok)
        XCTAssertFalse(session.isAuthed)
        XCTAssertEqual(session.lastError, "口令不正确")
    }

    // MARK: - 2. 一次凭据刷新与重试

    func testAuthFailureRefreshesOnceAndRetries() async throws {
        var loginCalls = 0
        var dataCalls = 0

        MockURLProtocol.handler = { record in
            switch record.path {
            case "/api/login":
                loginCalls += 1
                return .stub(MockURLProtocol.Stub(json: [
                    "success": true,
                    "data": ["token": "fresh-token"],
                ]))
            default:
                dataCalls += 1
                if dataCalls == 1 {
                    return .stub(MockURLProtocol.Stub(status: 401, json: ["success": false]))
                }
                // 第二次应带上刷新后的新 token。
                XCTAssertEqual(record.authorization, "Bearer fresh-token")
                return .stub(MockURLProtocol.Stub(json: [
                    "success": true,
                    "data": ["songs": [Self.songJSON(id: "1", name: "夜曲")]],
                ]))
            }
        }

        // 先登录拿到一个会被判失效的旧 token；这次登录本身也会打 /api/login，
        // 所以把计数清零，只统计「因鉴权失败而触发的刷新」。
        _ = await session.login(password: "p")
        loginCalls = 0
        session.adopt(token: "stale-token")
        session.onTokenExpired = { [weak session] in
            guard let session else { return false }
            return await session.relogin()
        }

        let songs = try await repository.search(keyword: "周杰伦", source: "netease")

        XCTAssertEqual(songs.count, 1)
        XCTAssertEqual(songs.first?.name, "夜曲")
        XCTAssertEqual(loginCalls, 1, "并发/重试只应触发一次刷新")
        XCTAssertEqual(dataCalls, 2, "原请求 + 一次重试")
    }

    // MARK: - 3. 重试失败返回登录

    func testAuthFailureAfterRefreshThrowsAuthRequired() async throws {
        MockURLProtocol.handler = { record in
            if record.path == "/api/login" {
                return .stub(MockURLProtocol.Stub(json: [
                    "success": true,
                    "data": ["token": "still-bad"],
                ]))
            }
            return .stub(MockURLProtocol.Stub(status: 403, json: ["success": false]))
        }

        _ = await session.login(password: "p")
        session.onTokenExpired = { [weak session] in
            guard let session else { return false }
            return await session.relogin()
        }

        do {
            _ = try await repository.search(keyword: "x", source: "netease")
            XCTFail("重试后仍是 403，应抛 AuthRequiredError")
        } catch is AuthRequiredError {
            // 符合预期：调用方据此回到登录页。
        } catch {
            XCTFail("期望 AuthRequiredError，实际 \(error)")
        }
    }

    func testRedirectToLoginCountsAsAuthFailure() async throws {
        MockURLProtocol.handler = { _ in
            .stub(MockURLProtocol.Stub(
                status: 302,
                json: [:],
                headers: ["Location": "/login?next=/proxy"]
            ))
        }

        do {
            _ = try await repository.search(keyword: "x", source: "netease")
            XCTFail("302 到 /login 应视为鉴权失败")
        } catch is AuthRequiredError {
        } catch {
            XCTFail("期望 AuthRequiredError，实际 \(error)")
        }
    }

    // MARK: - 4. 搜索空结果

    func testSearchEmptyResult() async throws {
        MockURLProtocol.handler = { record in
            XCTAssertEqual(record.query["types"], "search")
            XCTAssertEqual(record.query["name"], "不存在")
            return .stub(MockURLProtocol.Stub(json: ["success": true, "data": []]))
        }

        let songs = try await repository.search(keyword: "不存在", source: "netease")

        XCTAssertTrue(songs.isEmpty)
    }

    // MARK: - 5. 搜索错序返回（迟到的旧请求不得覆盖新结果）

    func testClearingSearchRemovesActiveQueryButKeepsSourceAndHistory() {
        let model = SearchModel(repository: repository)
        model.search(keyword: "晴天", source: "tencent")

        model.clear()

        XCTAssertEqual(model.keyword, "")
        XCTAssertEqual(model.state, .idle)
        XCTAssertFalse(model.searched)
        XCTAssertEqual(model.source, "tencent")
        XCTAssertEqual(model.history, ["晴天"])
    }

    func testStaleSearchResponseIsDiscarded() async throws {
        let model = SearchModel(repository: repository)

        MockURLProtocol.handler = { record in
            let name = record.query["name"] ?? ""
            // 模拟慢的那次（旧关键词）更晚返回。
            if name == "旧词" {
                Thread.sleep(forTimeInterval: 0.25)
                return .stub(MockURLProtocol.Stub(json: [
                    "success": true,
                    "data": ["songs": [Self.songJSON(id: "old", name: "旧结果")]],
                ]))
            }
            return .stub(MockURLProtocol.Stub(json: [
                "success": true,
                "data": ["songs": [Self.songJSON(id: "new", name: "新结果")]],
            ]))
        }

        model.search(keyword: "旧词", source: "netease")
        model.search(keyword: "新词", source: "netease")

        // 等到慢请求也结束。
        try await Task.sleep(nanoseconds: 600_000_000)

        XCTAssertEqual(model.results.count, 1)
        XCTAssertEqual(model.results.first?.name, "新结果", "迟到的旧响应必须被请求代次丢弃")
    }

    // MARK: - 6. 取流音质降级

    func testStreamQualityDowngradeIsReflected() async throws {
        MockURLProtocol.handler = { record in
            XCTAssertEqual(record.query["types"], "url")
            XCTAssertEqual(record.query["br"], "flac", "客户端要原样请求无损档")
            // 上游实际只给了 320k。
            return .stub(MockURLProtocol.Stub(json: [
                "success": true,
                "data": [
                    "url": "https://cdn.test/a.mp3",
                    "quality": "320",
                    "bitrate": 320,
                    "ext": "mp3",
                    "size": 8_000_000,
                    "preview": false,
                ],
            ]))
        }

        let info = try await repository.fetchStream(
            songId: "1",
            source: "netease",
            quality: "flac",
            mediaId: nil
        )

        XCTAssertEqual(info.url, "https://cdn.test/a.mp3")
        XCTAssertEqual(info.quality, "320", "降级后的实际档位要如实反映")
        XCTAssertEqual(info.bitrate, 320)
        XCTAssertEqual(info.fileExtension, "mp3")
        XCTAssertFalse(info.preview)
        XCTAssertTrue(info.isPlayable)
    }

    func testStreamResponseShapes() async throws {
        // 裸 URL 字符串形态。
        MockURLProtocol.handler = { _ in
            .stub(MockURLProtocol.Stub(status: 200, raw: "\"https://cdn.test/raw.flac\""))
        }
        let raw = try await repository.fetchStream(
            songId: "1", source: "netease", quality: "128", mediaId: nil
        )
        XCTAssertEqual(raw.url, "https://cdn.test/raw.flac")
        XCTAssertEqual(raw.fileExtension, "mp3", "裸 URL 无 ext 时按默认 mp3")

        // 单元素数组形态。
        MockURLProtocol.handler = { _ in
            .stub(MockURLProtocol.Stub(json: [["url": "https://cdn.test/first.mp3", "quality": "128"]]))
        }
        let first = try await repository.fetchStream(
            songId: "1", source: "netease", quality: "128", mediaId: nil
        )
        XCTAssertEqual(first.url, "https://cdn.test/first.mp3")
    }

    // MARK: - 7. 媒体 ID 传递

    func testMediaIdPassedAsMid() async throws {
        MockURLProtocol.handler = { record in
            XCTAssertEqual(record.query["mid"], "media-mid-9", "QQ 的 media_mid 必须以 mid 传递")
            return .stub(MockURLProtocol.Stub(json: [
                "url": "https://cdn.test/qq.mp3",
                "quality": "320",
            ]))
        }

        _ = try await repository.fetchStream(
            songId: "songmid-1",
            source: "tencent",
            quality: "320",
            mediaId: "media-mid-9"
        )
    }

    func testEmptyMediaIdIsOmitted() async throws {
        MockURLProtocol.handler = { record in
            XCTAssertNil(record.query["mid"], "没有 mediaId 时不应带空的 mid 参数")
            return .stub(MockURLProtocol.Stub(json: ["url": "https://cdn.test/a.mp3"]))
        }

        _ = try await repository.fetchStream(
            songId: "1", source: "netease", quality: "auto", mediaId: ""
        )
    }

    // MARK: - 8. 代理 URL 编码

    func testProxySearchURLIsPercentEncoded() async throws {
        let url = try client.makeRequest(
            method: "GET",
            path: "/proxy",
            query: [
                "types": "search",
                "name": "周杰伦 晴天",
                "source": "netease",
            ]
        ).url

        let text = url!.absoluteString
        XCTAssertTrue(text.hasPrefix("https://example.test/proxy?"))
        XCTAssertFalse(text.contains(" "), "空格必须编码")
        XCTAssertFalse(text.contains("周"), "中文必须百分号编码")
        XCTAssertTrue(text.contains("name=%E5%91%A8%E6%9D%B0%E4%BC%A6%20%E6%99%B4%E5%A4%A9"))
        // 查询项按 key 排序，保证同样的请求每次得到同一个 URL。
        XCTAssertTrue(text.contains("name=") && text.range(of: "name=")!.lowerBound < text.range(of: "source=")!.lowerBound)
    }

    func testPicProxyURLMatchesDartContract() throws {
        let url = try XCTUnwrap(AppConfig.picURL(picId: "pic-42", source: "netease"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(
            uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )

        XCTAssertEqual(components.path, "/proxy")
        XCTAssertEqual(query, [
            "types": "pic",
            "id": "pic-42",
            "source": "netease",
            "size": "300",
        ])
    }

    // MARK: - 附加：歌词与榜单解析

    func testLyricExtractsFromNestedPayload() async throws {
        MockURLProtocol.handler = { _ in
            .stub(MockURLProtocol.Stub(json: [
                "success": true,
                "data": ["lyric": "[00:01.00]第一行\n[00:03.50]第二行"],
            ]))
        }

        let raw = try await repository.fetchLyric(songId: "1", source: "netease")
        let lines = LyricParser.parse(raw)

        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].timeMs, 1000)
        XCTAssertEqual(lines[1].text, "第二行")
    }

    func testReturningToHomeReusesLeaderboardsUntilSourceChanges() async {
        MockURLProtocol.handler = { request in
            .stub(.init(json: [["id": request.query["source"] ?? "", "name": "榜单"]]))
        }
        let discover = DiscoverModel(repository: repository)

        await discover.loadLeaderboards(source: "netease")
        await discover.loadLeaderboards(source: "netease")
        await discover.loadLeaderboards(source: "tencent")

        XCTAssertEqual(MockURLProtocol.recorded.compactMap { $0.query["source"] }, ["netease", "tencent"])
        XCTAssertEqual(discover.leaderboards.map(\.id), ["tencent"])
    }

    func testReturningToDiscoverReusesEvenAnEmptySongList() async {
        MockURLProtocol.handler = { _ in .stub(.init(json: [[String: String]]())) }
        let discover = DiscoverModel(repository: repository)

        await discover.loadSongLists(source: "netease")
        await discover.loadSongLists(source: "netease")

        XCTAssertEqual(MockURLProtocol.recorded.count, 1)
        XCTAssertTrue(discover.songLists.isEmpty)
    }

    func testDiscoverRestoresFilterAndPagesUntilRefreshOrSourceChange() async throws {
        MockURLProtocol.handler = { request in
            let page = request.query["page"] ?? ""
            let count = page == "1" ? 30 : 1
            return .stub(.init(json: (1...count).map { ["id": "\(page)-\($0)"] }))
        }
        let discover = DiscoverModel(repository: repository)

        await discover.loadSongLists(source: "netease", tag: "流行")
        let lastItem = try XCTUnwrap(discover.songLists.last)
        discover.loadMoreSongLists(source: "netease", after: lastItem.id)
        await discover.loadSongLists(source: "netease")
        await discover.loadSongLists(source: "netease")

        XCTAssertEqual(discover.songListTag, "流行")
        XCTAssertEqual(discover.songLists.count, 31)
        XCTAssertEqual(MockURLProtocol.recorded.count, 2)

        await discover.loadSongLists(source: "netease", force: true)
        XCTAssertEqual(discover.songLists.count, 30)
        await discover.loadSongLists(source: "tencent")
        XCTAssertEqual(discover.songListTag, "")
        XCTAssertEqual(MockURLProtocol.recorded.map { $0.query["page"] }, ["1", "2", "1", "1"])
        XCTAssertEqual(MockURLProtocol.recorded.map { $0.query["tag"] }, ["流行", "流行", "流行", nil])
    }

    func testDiscoverDoesNotCacheAnHTTPFailureAsAnEmptyList() async {
        MockURLProtocol.handler = { _ in .stub(.init(status: 503, json: ["error": "unavailable"])) }
        let discover = DiscoverModel(repository: repository)
        await discover.loadSongLists(source: "netease")
        XCTAssertNotNil(discover.songListError)

        MockURLProtocol.handler = { _ in .stub(.init(json: [["id": "song-list"]])) }
        await discover.loadSongLists(source: "netease")
        XCTAssertEqual(discover.songLists.map(\.id), ["song-list"])
        XCTAssertNil(discover.songListError)
    }

    func testLeaderboardListToleratesLegacyKeys() async throws {
        MockURLProtocol.handler = { _ in
            .stub(MockURLProtocol.Stub(json: [
                "success": true,
                "data": [
                    ["bangId": "16", "name": "热歌榜", "cover": "https://img.test/1.jpg"],
                    ["id": "17", "name": "新歌榜", "source": "netease"],
                ],
            ]))
        }

        let items = try await repository.fetchLeaderboardList(source: "netease")

        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].id, "16", "缺少 id 时回落到 bangId")
        XCTAssertEqual(items[0].coverUrl, "https://img.test/1.jpg")
        XCTAssertEqual(items[0].source, "kw", "缺 source 时沿用 Dart 端默认值")
        XCTAssertEqual(items[1].source, "netease")
    }

    // MARK: - 夹具

    static func songJSON(id: String, name: String) -> [String: Any] {
        [
            "id": id,
            "name": name,
            "artist": "周杰伦",
            "album": "范特西",
            "pic_id": "pic-\(id)",
            "url_id": "url-\(id)",
            "lyric_id": "lyr-\(id)",
            "source": "netease",
        ]
    }
}
