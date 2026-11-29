import Foundation
import Combine

/// 睡眠定时器，对应 `frontend/lib/services/sleep_timer_service.dart`。
///
/// 到点后回调 `onExpired`（由 `AppEnvironment` 接到「暂停播放」）。
@MainActor
final class SleepTimer: ObservableObject {
    struct Preset: Identifiable, Hashable {
        let label: String
        let duration: TimeInterval
        var id: String { label }

        static let all: [Preset] = [
            Preset(label: "15 分钟", duration: 15 * 60),
            Preset(label: "30 分钟", duration: 30 * 60),
            Preset(label: "45 分钟", duration: 45 * 60),
            Preset(label: "1 小时", duration: 60 * 60),
            Preset(label: "1.5 小时", duration: 90 * 60),
            Preset(label: "2 小时", duration: 120 * 60)
        ]
    }

    @Published private(set) var remaining: TimeInterval?
    @Published private(set) var active = false

    /// 到点回调。
    var onExpired: (() -> Void)?

    private var timer: Timer?

    /// 对应 `_formatRemaining`：「剩余 3 分 05 秒」/「剩余 42 秒」。
    var remainingLabel: String? {
        guard let remaining, remaining > 0 else { return nil }
        let total = Int(remaining.rounded(.up))
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if minutes > 0 {
            return String(format: "剩余 %d 分 %02d 秒", minutes, seconds)
        }
        return "剩余 \(seconds) 秒"
    }

    func start(_ duration: TimeInterval) {
        timer?.invalidate()
        remaining = duration
        active = true
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        remaining = nil
        active = false
    }

    private func tick() {
        guard let current = remaining else {
            cancel()
            onExpired?()
            return
        }
        if current <= 1 {
            cancel()
            onExpired?()
        } else {
            remaining = current - 1
        }
    }

    deinit {
        timer?.invalidate()
    }
}
