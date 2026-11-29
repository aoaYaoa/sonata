import AVFoundation
import Foundation

/// `AVQueuePlayer` 实现。对应 `frontend/lib/platform/just_audio_engine.dart`。
///
/// 队列由 `PlaybackStore` 决定「当前曲 + 已确定的下一首」，本类只负责把这两项
/// 填进 `AVPlayerItem` 并回写真实播放状态。
@MainActor
final class QueuePlayerEngine: NSObject, PlaybackEngine {
    var onEvent: ((PlaybackEngineEvent) -> Void)?

    private let player = AVQueuePlayer()
    private var timeObserver: Any?
    private var itemObservers: [NSKeyValueObservation] = []
    private var lastStalled = false
    private var loadedURL: URL?
    /// 暂停状态下设置的倍速，等真正 `play()` 时再套用（`defaultRate` 要求 macOS 13）。
    private var pendingRate: Float = 1.0

    override init() {
        super.init()
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = true
        configureAudioSession()
        addPeriodicObserver()
        observeBufferedRanges()
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
    }

    // MARK: - 音频会话

    private func configureAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        #endif
    }

    private func addPeriodicObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            self.onEvent?(.timeChanged(time.seconds))
            self.reportBufferedRanges()
            self.reportStallState()
        }
    }

    private func observeBufferedRanges() {
        guard let item = player.currentItem else { return }
        itemObservers = [
            item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                Task { @MainActor in
                    guard let self, self.player.currentItem === item else { return }
                    switch item.status {
                    case .readyToPlay:
                        self.onEvent?(.readyToPlay(duration: item.duration.seconds))
                    case .failed:
                        let message = item.error?.localizedDescription ?? "音频加载失败"
                        self.onEvent?(.failed(message))
                    default:
                        break
                    }
                }
            },
            item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.reportStallState() }
            },
        ]
    }

    private func reportBufferedRanges() {
        onEvent?(.bufferedRangesChanged(loadedRanges()))
    }

    private func reportStallState() {
        guard let item = player.currentItem else { return }
        let stalled = item.isPlaybackBufferEmpty && !item.isPlaybackLikelyToKeepUp
        if stalled != lastStalled {
            lastStalled = stalled
            onEvent?(.stalled(stalled))
        }
    }

    // MARK: - PlaybackEngine

    func load(url: URL, autoplay: Bool) async throws {
        loadedURL = url
        itemObservers.removeAll()
        player.removeAllItems()
        let item = AVPlayerItem(url: url)
        guard player.canInsert(item, after: nil) else {
            throw InvalidResponseError(detail: "无法加载音频地址")
        }
        player.insert(item, after: nil)
        observeBufferedRanges()
        if autoplay {
            player.play()
        }
    }

    func play() {
        if pendingRate != 1.0, player.rate == 0 {
            player.rate = pendingRate
        }
        player.play()
    }

    func pause() {
        player.pause()
    }

    func seek(to time: TimeInterval) {
        let target = CMTime(seconds: max(0, time), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ rate: Float) {
        // 暂停状态下设置 rate 会被系统忽略，需要先记录；这里只在播放时立即生效。
        if player.rate != 0 {
            player.rate = rate
            pendingRate = rate
        } else {
            // `defaultRate` 要求 macOS 13；12 上退化为「记下来，等 play() 时再套用」。
            if #available(iOS 16.0, macOS 13.0, *) {
                player.defaultRate = rate
            }
            pendingRate = rate
        }
    }

    func setVolume(_ volume: Float) {
        player.volume = volume
    }

    func stop() {
        player.pause()
        player.removeAllItems()
        loadedURL = nil
    }

    func currentTime() -> TimeInterval {
        player.currentTime().seconds
    }

    func currentDuration() -> TimeInterval {
        let duration = player.currentItem?.duration.seconds ?? 0
        return duration.isFinite ? max(0, duration) : 0
    }

    func loadedRanges() -> [ClosedRange<TimeInterval>] {
        guard let item = player.currentItem else { return [] }
        return item.loadedTimeRanges.compactMap { value in
            let range = value.timeRangeValue
            let start = range.start.seconds
            let end = (range.start + range.duration).seconds
            guard start.isFinite, end.isFinite, end > start else { return nil }
            return start...end
        }
    }
}
