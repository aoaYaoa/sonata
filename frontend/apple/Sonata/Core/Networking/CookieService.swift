import Foundation

/// Cookie 上传状态，对应 `frontend/lib/services/cookie_service.dart` 的 `CookieStatus`。
struct CookieStatus: Equatable {
    var exists: Bool
    /// Unix 秒级时间戳，0 表示无过期信息。
    var expiry: Int?

    static let missing = CookieStatus(exists: false, expiry: nil)

    var isExpired: Bool {
        guard exists, let expiry, expiry != 0 else { return false }
        return Date(timeIntervalSince1970: TimeInterval(expiry)) < Date()
    }

    var daysUntilExpiry: Int? {
        guard exists, let expiry, expiry != 0 else { return nil }
        let exp = Date(timeIntervalSince1970: TimeInterval(expiry))
        return Calendar.current.dateComponents([.day], from: Date(), to: exp).day
    }

    var label: String {
        if !exists { return "未上传" }
        guard let expiry, expiry != 0 else { return "已上传（无过期信息）" }
        guard let days = daysUntilExpiry else { return "已上传" }
        if days < 0 { return "已过期" }
        if days == 0 { return "今天过期" }
        return "\(days) 天后过期"
    }

    static func from(json: Any?) -> CookieStatus {
        guard let dict = json as? [String: Any] else { return .missing }
        let expiry = (dict["expiry"] as? NSNumber)?.intValue
        return CookieStatus(exists: dict["exists"] as? Bool ?? false, expiry: expiry)
    }
}

/// Cookie 管理，对齐 `CookieService`。
///
/// `GET /api/cookies/status` 回 `{youtube:{exists,expiry}, bilibili:{...}}`，
/// `POST /api/cookies/upload?type=youtube|bilibili` 以 multipart 字段 `file` 上传
/// Netscape 格式的纯文本 cookie 文件，回 `{success, expiry}`。
@MainActor
final class CookieService {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchStatus() async throws -> [String: CookieStatus] {
        let result = try await client.get("/api/cookies/status")
        let payload = try result.dictionary()
        return [
            "youtube": CookieStatus.from(json: payload["youtube"]),
            "bilibili": CookieStatus.from(json: payload["bilibili"])
        ]
    }

    func upload(type: String, fileURL: URL) async throws -> CookieStatus {
        let data = try Data(contentsOf: fileURL)
        let result = try await client.postFile(
            "/api/cookies/upload",
            query: ["type": type],
            filename: "cookies.txt",
            data: data
        )
        let payload = try result.dictionary()
        guard payload["success"] as? Bool == true else {
            let message = payload["error"] as? String ?? "上传失败"
            throw InvalidResponseError(detail: message)
        }
        let expiry = (payload["expiry"] as? NSNumber)?.intValue
        return CookieStatus(exists: true, expiry: expiry)
    }
}
