import Foundation
import Combine

/// 调试日志总线，对应 `frontend/lib/services/debug_log_bus.dart`。
///
/// Flutter 端是个静态 `StreamController.broadcast()`；Swift 侧用
/// `@Published` 数组 + 200 条上限，直接可绑到 SwiftUI 列表。
@MainActor
final class DebugLogBus: ObservableObject {
    static let shared = DebugLogBus()

    static let limit = 200

    @Published private(set) var entries: [String] = []

    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private init() {}

    func add(_ message: String) {
        append(message)
    }

    /// 带时间戳的记录，供 UI 与测试共用。
    func log(_ message: String) {
        append("[\(formatter.string(from: Date()))] \(message)")
    }

    func clear() {
        entries.removeAll()
    }

    private func append(_ line: String) {
        entries.append(line)
        if entries.count > Self.limit {
            entries.removeFirst(entries.count - Self.limit)
        }
    }
}
