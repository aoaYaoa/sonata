import Foundation

/// 本地快照存储，对应 `frontend/lib/services/persistent_state_service.dart` 与
/// `frontend/lib/services/storage_service.dart` 的本地部分。
///
/// 用 Application Support 下的单个 JSON 文件，带版本号，便于后续迁移与损坏回退。
@MainActor
final class LocalStateStore {
    struct Snapshot: Codable {
        var version: Int
        var updatedAt: Date
        var queue: QueueState?
        var favorites: FavoritesState?
        var settings: SettingsSnapshot?
        var localSongs: LocalSongsState?
        var playlists: PlaylistsState?
        var history: HistoryState?
        var playback: PlaybackSnapshot?
        /// 搜索历史只存本地，不参与云端合并（Flutter 端同样走 `searchHistory` 本地键）。
        var searchHistory: [String]?

        enum CodingKeys: String, CodingKey {
            case version, updatedAt, queue, favorites, settings, localSongs, playlists, history, playback
            case searchHistory
        }
    }

    struct QueueState: Codable {
        var updatedAt: Date
        var songs: [[String: AnyCodableValue]]
        var currentIndex: Int?
        var mode: String?
    }

    struct FavoritesState: Codable {
        var updatedAt: Date
        var songs: [[String: AnyCodableValue]]
    }

    struct SettingsSnapshot: Codable {
        var updatedAt: Date
        var data: [String: AnyCodableValue]
    }

    struct LocalSongsState: Codable {
        var updatedAt: Date
        var songs: [[String: AnyCodableValue]]
    }

    struct PlaylistsState: Codable {
        var updatedAt: Date
        var playlists: [PlaylistPayload]
    }

    struct HistoryState: Codable {
        var updatedAt: Date
        var songs: [[String: AnyCodableValue]]
    }

    struct PlaybackSnapshot: Codable {
        var updatedAt: Date
        var songId: String?
        var positionSeconds: Double?
        var quality: String?
        var speed: Double?
    }

    struct PlaylistPayload: Codable {
        var id: String
        var name: String
        var createdAt: Date
        var songs: [[String: AnyCodableValue]]
    }

    private let fileURL: URL
    private let currentVersion = 1

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let dir = base.appendingPathComponent("Sonata", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("state.json")
        }
    }

    var location: URL { fileURL }

    func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(Snapshot.self, from: data)
        } catch {
            // 损坏数据按「没有本地状态」处理，由云同步兜底（任务 5 的「损坏数据」用例）。
            return nil
        }
    }

    func save(_ snapshot: Snapshot) {
        var snapshot = snapshot
        snapshot.version = currentVersion
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// 能承载任意 JSON 值的容器，用于把上游的松结构歌曲对象原样存盘再读回。
enum AnyCodableValue: Codable, Hashable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([AnyCodableValue])
    case object([String: AnyCodableValue])
    case null

    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if single.decodeNil() { self = .null; return }
        if let v = try? single.decode(Bool.self) { self = .bool(v); return }
        if let v = try? single.decode(Int.self) { self = .int(v); return }
        if let v = try? single.decode(Double.self) { self = .double(v); return }
        if let v = try? single.decode(String.self) { self = .string(v); return }
        if let v = try? single.decode([AnyCodableValue].self) { self = .array(v); return }
        if let v = try? single.decode([String: AnyCodableValue].self) { self = .object(v); return }
        self = .null
    }

    func encode(to encoder: Encoder) throws {
        var single = encoder.singleValueContainer()
        switch self {
        case .string(let v): try single.encode(v)
        case .int(let v): try single.encode(v)
        case .double(let v): try single.encode(v)
        case .bool(let v): try single.encode(v)
        case .array(let v): try single.encode(v)
        case .object(let v): try single.encode(v)
        case .null: try single.encodeNil()
        }
    }

    var anyValue: Any {
        switch self {
        case .string(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .bool(let v): return v
        case .array(let v): return v.map(\.anyValue)
        case .object(let v): return v.mapValues(\.anyValue)
        case .null: return NSNull()
        }
    }

    static func wrap(_ any: Any) -> AnyCodableValue {
        switch any {
        case let v as String: return .string(v)
        case let v as Int: return .int(v)
        case let v as Double: return .double(v)
        case let v as Bool: return .bool(v)
        case let v as [Any]: return .array(v.map(wrap))
        case let v as [String: Any]: return .object(v.mapValues(wrap))
        default: return .null
        }
    }

    static func dictionary(from value: AnyCodableValue) -> [String: Any] {
        if case .object(let dict) = value { return dict.mapValues(\.anyValue) }
        return [:]
    }
}
