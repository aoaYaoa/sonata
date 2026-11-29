import Foundation

/// 用一个 `URLProtocol` 子类接管请求，让合同测试不必碰真实网络。
///
/// 每个用例先 `MockURLProtocol.handler = { request in ... }` 再发请求；
/// 记录下来的 `requests` 用于断言方法、路径、查询串和 Bearer 头。
final class MockURLProtocol: URLProtocol {
    /// 一条被记录下来的请求，字段已拆好，断言时不用自己再解析 URL。
    struct Recorded {
        let method: String
        let url: URL
        let path: String
        let query: [String: String]
        let authorization: String?
        let body: Data?

        var queryKeys: [String] { query.keys.sorted() }

        func jsonBody() -> [String: Any] {
            guard let body,
                  let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
            else { return [:] }
            return object
        }
    }

    struct Stub {
        let status: Int
        let body: Data
        let headers: [String: String]

        init(status: Int = 200, json: Any, headers: [String: String] = [:]) {
            self.status = status
            self.body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
            self.headers = headers
        }

        init(status: Int, raw: String, headers: [String: String] = [:]) {
            self.init(status: status, body: Data(raw.utf8), headers: headers)
        }

        init(status: Int = 200, body: Data, headers: [String: String] = [:]) {
            self.status = status
            self.body = body
            self.headers = headers
        }
    }

    /// 请求处理器：入参是本次请求，出参是桩响应。抛错时用 `.error` 表示网络失败。
    enum Outcome {
        case stub(Stub)
        case failure(Error)
    }

    nonisolated(unsafe) static var handler: ((Recorded) -> Outcome)?
    nonisolated(unsafe) static var recorded: [Recorded] = []

    static func reset() {
        handler = nil
        recorded = []
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    // MARK: - URLProtocol

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            body = MockURLProtocol.drain(stream)
        }
        let components = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }
        let record = Recorded(
            method: request.httpMethod ?? "GET",
            url: request.url ?? URL(string: "about:blank")!,
            path: components?.path ?? "",
            query: query,
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            body: body
        )
        MockURLProtocol.recorded.append(record)

        guard let handler = MockURLProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }
        switch handler(record) {
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .stub(let stub):
            let response = HTTPURLResponse(
                url: record.url,
                statusCode: stub.status,
                httpVersion: "HTTP/1.1",
                headerFields: stub.headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !stub.body.isEmpty {
                client?.urlProtocol(self, didLoad: stub.body)
            }
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    private static func drain(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 4096
        var buffer = [UInt8](repeating: 0, count: size)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: size)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
