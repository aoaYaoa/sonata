import Foundation

/// 远端状态快照，逐字段对应 `frontend/lib/services/remote_state_models.dart`。
/// 这是与 Flutter 端共用的线上格式，**不能改字段名或合并语义**。
struct RemoteStateSnapshot {
    struct SubState {
        var updatedAt: Date
        var payload: [String: Any]
    }

    var version: Int
    var updatedAt: Date
    var queue: SubState?
    var favorites: SubState?
    var settings: SubState?
    var localSongs: SubState?

    static let emptyDate = Date(timeIntervalSince1970: 0)

    init(version: Int = 1, updatedAt: Date = RemoteStateSnapshot.emptyDate) {
        self.version = version
        self.updatedAt = updatedAt
    }

    // MARK: - 解析

    static func from(json: [String: Any]) -> RemoteStateSnapshot {
        var snapshot = RemoteStateSnapshot()
        snapshot.version = (json["version"] as? Int) ?? 1
        if let raw = json["updatedAt"] as? String, let date = isoDate(raw) {
            snapshot.updatedAt = date
        }
        snapshot.queue = subState(json["queue"])
        snapshot.favorites = subState(json["favorites"])
        snapshot.settings = subState(json["settings"])
        snapshot.localSongs = subState(json["localSongs"])
        return snapshot
    }

    /// 子状态统一是 `{updatedAt, ...}`；`songs` 与 `data` 都保留原始结构。
    private static func subState(_ raw: Any?) -> SubState? {
        guard let dict = raw as? [String: Any] else { return nil }
        let updatedAt = (dict["updatedAt"] as? String).flatMap(isoDate) ?? emptyDate
        var payload = dict
        payload.removeValue(forKey: "updatedAt")
        return SubState(updatedAt: updatedAt, payload: payload)
    }

    static func isoDate(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    // MARK: - 序列化

    func toJSON() -> [String: Any] {
        var json: [String: Any] = [
            "version": version,
            "updatedAt": RemoteStateSnapshot.isoString(updatedAt),
        ]
        if let queue { json["queue"] = Self.encodeSubState(queue) }
        if let favorites { json["favorites"] = Self.encodeSubState(favorites) }
        if let settings { json["settings"] = Self.encodeSubState(settings) }
        if let localSongs { json["localSongs"] = Self.encodeSubState(localSongs) }
        return json
    }

    private static func encodeSubState(_ state: SubState) -> [String: Any] {
        var dict = state.payload
        dict["updatedAt"] = isoString(state.updatedAt)
        return dict
    }

    // MARK: - 合并

    /// 逐子状态取 `updatedAt` 较新者（严格 after，相等时保留 current），
    /// `version` 取大，快照 `updatedAt` 取所有候选的最大值。
    /// 这是 `RemoteStateSnapshot.mergeWith` 的逐行等价实现。
    func mergeWith(_ other: RemoteStateSnapshot) -> RemoteStateSnapshot {
        var merged = RemoteStateSnapshot(
            version: max(version, other.version),
            updatedAt: updatedAt
        )
        merged.queue = Self.newer(queue, other.queue)
        merged.favorites = Self.newer(favorites, other.favorites)
        merged.settings = Self.newer(settings, other.settings)
        merged.localSongs = Self.newer(localSongs, other.localSongs)

        var latest = max(updatedAt, other.updatedAt)
        for state in [queue, favorites, settings, localSongs, other.queue, other.favorites, other.settings, other.localSongs] {
            if let state, state.updatedAt > latest { latest = state.updatedAt }
        }
        merged.updatedAt = latest
        return merged
    }

    private static func newer(_ a: SubState?, _ b: SubState?) -> SubState? {
        guard let a else { return b }
        guard let b else { return a }
        return b.updatedAt > a.updatedAt ? b : a
    }
}
