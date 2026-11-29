import Foundation

/// 播放模式，对应 Flutter 端播放页的「列表循环 / 单曲循环 / 随机播放」。
enum PlaybackMode: String, CaseIterable, Identifiable {
    case sequential
    case repeatAll
    case repeatOne
    case shuffle

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sequential: return "顺序播放"
        case .repeatAll: return "列表循环"
        case .repeatOne: return "单曲循环"
        case .shuffle: return "随机播放"
        }
    }

    var symbol: String {
        switch self {
        case .sequential: return "arrow.right"
        case .repeatAll: return "repeat"
        case .repeatOne: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    var next: PlaybackMode {
        let all = PlaybackMode.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}

/// 播放请求的可观察快照，供 SwiftUI 直接绑定。
struct PlaybackSnapshot: Equatable {
    var song: Song?
    var isPlaying = false
    var isLoading = false
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    var bufferedRanges: [ClosedRange<TimeInterval>] = []
    var quality: String = ""
    var errorMessage: String?
    var canRetry = false

    static let idle = PlaybackSnapshot()
}

/// 播放引擎抽象。真机用 `QueuePlayerEngine`（AVQueuePlayer），测试注入假实现。
@MainActor
protocol PlaybackEngine: AnyObject {
    var onEvent: ((PlaybackEngineEvent) -> Void)? { get set }
    func load(url: URL, autoplay: Bool) async throws
    func play()
    func pause()
    func seek(to time: TimeInterval)
    func setRate(_ rate: Float)
    func setVolume(_ volume: Float)
    func stop()
    func currentTime() -> TimeInterval
    func currentDuration() -> TimeInterval
    func loadedRanges() -> [ClosedRange<TimeInterval>]
}

enum PlaybackEngineEvent {
    case readyToPlay(duration: TimeInterval)
    case timeChanged(TimeInterval)
    case bufferedRangesChanged([ClosedRange<TimeInterval>])
    case failed(String)
    case playbackEnded
    case stalled(Bool)
}
