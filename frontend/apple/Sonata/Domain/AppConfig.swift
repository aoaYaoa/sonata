import Foundation

/// 应用级配置，对应 `frontend/lib/services/app_config.dart`。
enum AppConfig {
    /// 与 Flutter 端保持同一个后端，数据格式与接口完全复用。
    static let baseUrl = "https://solara.uonoe.com"

    static let sources: [String] = MusicSource.allCases.map(\.rawValue)

    static let genres = [
        "流行", "摇滚", "古典", "民谣", "电子", "爵士", "说唱",
        "乡村", "蓝调", "R&B", "金属", "嘻哈", "轻音乐",
    ]

    /// 云同步用的 storage key。**不可改**：改了就读不到 Flutter 端已写的数据。
    static let remoteStateKey = "solara_state"

    /// 会话凭据在 Keychain 里的服务名。
    static let keychainService = "com.uonoe.solara.swiftui.session"

    /// 封面走 `/proxy?types=pic`，与 Dart 端 `buildPicProxyUrl` 完全同构：
    /// 纯拼 URL，不发请求。`size` 只是给上游的提示。
    static func picProxyURL(picId: String, source: String, size: Int = 300) -> URL? {
        guard !picId.isEmpty else { return nil }
        var components = URLComponents(string: baseUrl + "/proxy")
        components?.queryItems = [
            URLQueryItem(name: "types", value: "pic"),
            URLQueryItem(name: "id", value: picId),
            URLQueryItem(name: "source", value: source),
            URLQueryItem(name: "size", value: String(size)),
        ]
        return components?.url
    }

    /// `SongRow` 等视图直接用这个；没有 `picId` 时回落 `picUrl`。
    static func picURL(picId: String, source: String, size: Int = 300) -> URL? {
        picProxyURL(picId: picId, source: source, size: size)
    }
}
