import Foundation

/// 请求凭据失效（401 / 403 / 302 到 /login）时抛出，
/// 对应 `frontend/lib/data/solara_repository.dart` 的 `AuthRequiredException`。
struct AuthRequiredError: LocalizedError {
    var errorDescription: String? { "线上服务访问凭据不可用" }
}

/// 上游返回了无法解析的响应体。
struct InvalidResponseError: LocalizedError {
    let detail: String
    var errorDescription: String? { detail }
}

/// 轻量 HTTP 客户端，行为对齐 `frontend/lib/data/api/api_client.dart`：
/// - `followRedirects = false`（302 视为鉴权失败）
/// - 非 5xx 都当正常响应交给调用方判断
/// - 带 Bearer 头
/// - 401/403/302 时触发**一次**凭据刷新并重试一次
@MainActor
final class APIClient {
    let baseURL: String
    private let session: SessionStore
    private let urlSession: URLSession

    /// 允许测试注入 `URLProtocol`。
    init(baseURL: String, session: SessionStore, configuration: URLSessionConfiguration = .default) {
        self.baseURL = baseURL
        self.session = session
        let config = configuration
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 90
        self.urlSession = URLSession(configuration: config)
    }

    // MARK: - 登录（不需要 token）

    /// `POST /api/login`，body `{"password": "..."}`。
    /// 返回 `data.token`；口令错误时返回 nil。
    /// `urlSession` 可注入，供合同测试用 `URLProtocol` 拦截。
    static func login(
        baseURL: String,
        password: String,
        urlSession: URLSession = .shared
    ) async throws -> String? {
        guard let url = URL(string: baseURL + "/api/login") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["password": password])
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        guard http.statusCode == 200 else { return nil }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard (root["success"] as? Bool) == true else { return nil }
        if let payload = root["data"] as? [String: Any], let token = payload["token"] as? String {
            return token
        }
        return nil
    }

    // MARK: - 通用请求

    /// 发一次请求。`retryOnAuth` 只允许重试一次，避免死循环。
    func send(_ request: URLRequest, retryOnAuth: Bool = true) async throws -> HTTPResult {
        if session.token == nil { _ = await session.relogin() }
        var request = request
        if let token = session.token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw InvalidResponseError(detail: "响应缺少 HTTP 状态")
        }
        // 诊断日志只记请求类别与状态，绝不带 query 值、口令或响应体。
        DebugLogBus.shared.log("\(request.httpMethod ?? "GET") \(Self.category(of: request.url)) → \(http.statusCode)")
        let location = http.value(forHTTPHeaderField: "Location") ?? ""
        let authFailed = http.statusCode == 401 || http.statusCode == 403
            || (http.statusCode == 302 && location.contains("/login"))

        if authFailed && retryOnAuth, let onTokenExpired = session.onTokenExpired {
            let refreshed = await onTokenExpired()
            if refreshed {
                var retry = request
                retry.setValue(nil, forHTTPHeaderField: "Authorization")
                if let token = session.token, !token.isEmpty {
                    retry.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
                let (retryData, retryResponse) = try await urlSession.data(for: retry)
                guard let retryHTTP = retryResponse as? HTTPURLResponse else {
                    throw InvalidResponseError(detail: "重试响应缺少 HTTP 状态")
                }
                let result = HTTPResult(status: retryHTTP.statusCode, headers: retryHTTP, data: retryData)
                try result.ensureAuthed()
                return result
            }
        }

        let result = HTTPResult(status: http.statusCode, headers: http, data: data)
        try result.ensureAuthed()
        return result
    }

    /// 把 URL 归到一个「类别」上，够定位问题又不泄露参数值。
    static func category(of url: URL?) -> String {
        guard let url else { return "?" }
        let path = url.path
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return path
        }
        if path == "/proxy", let types = items.first(where: { $0.name == "types" })?.value {
            return "/proxy?types=\(types)"
        }
        return path
    }

    func get(_ path: String, query: [String: String] = [:], retryOnAuth: Bool = true) async throws -> HTTPResult {
        let request = try makeRequest(method: "GET", path: path, query: query)
        return try await send(request, retryOnAuth: retryOnAuth)
    }

    func postJSON(_ path: String, body: Any, retryOnAuth: Bool = true) async throws -> HTTPResult {
        var request = try makeRequest(method: "POST", path: path, query: [:])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request, retryOnAuth: retryOnAuth)
    }

    /// `POST` 一个 `multipart/form-data` 请求，字段名固定 `file`，
    /// 对应 `frontend/lib/services/cookie_service.dart` 的 `FormData` 上传。
    func postFile(
        _ path: String,
        query: [String: String] = [:],
        fieldName: String = "file",
        filename: String,
        data: Data,
        mimeType: String = "text/plain",
        retryOnAuth: Bool = true
    ) async throws -> HTTPResult {
        var request = try makeRequest(method: "POST", path: path, query: query)
        let boundary = "SonataBoundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func append(_ string: String) { body.append(Data(string.utf8)) }
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(filename)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(data)
        append("\r\n--\(boundary)--\r\n")
        request.httpBody = body
        return try await send(request, retryOnAuth: retryOnAuth)
    }

    func deleteJSON(_ path: String, body: Any, retryOnAuth: Bool = true) async throws -> HTTPResult {
        var request = try makeRequest(method: "DELETE", path: path, query: [:])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await send(request, retryOnAuth: retryOnAuth)
    }

    /// 用 `URLComponents` 拼查询串，中文与特殊字符都交给系统编码。
    func makeRequest(method: String, path: String, query: [String: String]) throws -> URLRequest {
        guard var components = URLComponents(string: baseURL + path) else {
            throw InvalidResponseError(detail: "无法构造 URL: \(path)")
        }
        if !query.isEmpty {
            components.queryItems = query
                .sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw InvalidResponseError(detail: "无法构造 URL: \(path)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        return request
    }

    /// 纯拼 URL（不请求），用于封面代理地址。
    func url(path: String, query: [String: String]) -> URL? {
        guard var components = URLComponents(string: baseURL + path) else { return nil }
        if !query.isEmpty {
            components.queryItems = query
                .sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return components.url
    }
}

/// 响应包装，把「鉴权失败」判定集中在一处。
struct HTTPResult {
    let status: Int
    let headers: HTTPURLResponse
    let data: Data

    var location: String { headers.value(forHTTPHeaderField: "Location") ?? "" }

    /// 与 Dart 端 `_ensureAuthed` 完全一致：302 / 401 / 403 / Location 含 `/login`。
    func ensureAuthed() throws {
        if status == 401 || status == 403 || status == 302 || location.contains("/login") {
            throw AuthRequiredError()
        }
    }

    func jsonObject() throws -> Any {
        guard !data.isEmpty else { return [:] as [String: Any] }
        // `.fragmentsAllowed`：上游某些音源会直接回一个裸 JSON 字符串（形如 `"https://..."`），
        // Dio 能解析，`JSONSerialization` 默认不能。
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    func dictionary() throws -> [String: Any] {
        (try jsonObject()) as? [String: Any] ?? [:]
    }

    func array() throws -> [Any] {
        (try jsonObject()) as? [Any] ?? []
    }
}
