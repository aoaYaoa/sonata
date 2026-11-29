import Foundation
@testable import Sonata

/// 可编排的播放引擎：记录调用顺序，按需上报事件，可注入加载失败。
@MainActor
final class FakePlaybackEngine: PlaybackEngine {
    var onEvent: ((PlaybackEngineEvent) -> Void)?

    /// 每次 `load` 的调用顺序，用来验证「先 pause 再换源」之类的时序。
    private(set) var calls: [String] = []
    private(set) var loadedURLs: [URL] = []
    private(set) var rates: [Float] = []
    private(set) var volume: Float = 1
    private(set) var isPlaying = false
    private(set) var stopped = false
    private var time: TimeInterval = 0

    /// 设成非 nil 时，下一次 `load` 抛这个错（模拟直链失效）。
    var loadError: Error?
    /// 打开后 `load` 会一直挂起，直到测试调用 `releaseLoad()`（模拟慢网络/卡住的加载）。
    var hangsLoad = false
    /// `load` 完成后自动上报的时长。
    var reportedDuration: TimeInterval = 200

    private var waiting: CheckedContinuation<Void, Never>?

    func load(url: URL, autoplay: Bool) async throws {
        calls.append("load")
        loadedURLs.append(url)
        if hangsLoad {
            hangsLoad = false
            await withCheckedContinuation { self.waiting = $0 }
        }
        if let loadError {
            self.loadError = nil
            throw loadError
        }
        isPlaying = autoplay
        if autoplay { calls.append("play") }
        onEvent?(.readyToPlay(duration: reportedDuration))
    }

    /// 放行一个卡住的 `load`。
    func releaseLoad() {
        waiting?.resume()
        waiting = nil
    }

    func play() {
        calls.append("play")
        isPlaying = true
    }

    func pause() {
        calls.append("pause")
        isPlaying = false
    }

    func seek(to time: TimeInterval) {
        calls.append("seek:\(time)")
        self.time = time
    }

    func setRate(_ rate: Float) {
        rates.append(rate)
    }

    func setVolume(_ volume: Float) {
        self.volume = volume
    }

    func stop() {
        calls.append("stop")
        stopped = true
        isPlaying = false
    }

    func currentTime() -> TimeInterval { time }
    func currentDuration() -> TimeInterval { reportedDuration }
    func loadedRanges() -> [ClosedRange<TimeInterval>] { [] }

    // MARK: - 事件注入

    func emitTime(_ time: TimeInterval) {
        self.time = time
        onEvent?(.timeChanged(time))
    }

    func emitEnded() {
        isPlaying = false
        onEvent?(.playbackEnded)
    }

    func emitFailure(_ message: String = "直链已过期") {
        onEvent?(.failed(message))
    }
}

/// 可编排的取流服务：记录每首歌被解析了几次，能挂起、能失败。
@MainActor
final class FakeStreamResolver: StreamResolving {
    struct Call: Equatable {
        var songId: String
        var source: String
        var quality: String
        var mediaId: String?
        var usePrefetch: Bool
    }

    private(set) var calls: [Call] = []
    private(set) var prefetchCalls: [(index: Int, quality: String, forceRefresh: Bool)] = []

    /// 每首歌真正打过几次网络（预取也算一次，命中缓存不算）。
    private(set) var resolveCounts: [String: Int] = [:]
    /// 预取好的地址：`song.id` → url。命中即删，与真实实现一致。
    private(set) var prefetchCache: [String: String] = [:]

    var loadError: Error?
    /// 手动控制返回的地址，默认按 id 拼一个。
    var urlBuilder: (String) -> String = { "https://cdn.test/\($0).mp3" }
    /// 模拟慢取流。
    var delay: TimeInterval = 0
    /// 预取调用时是否也要真的走 resolve 计数。
    var prefetchResolves = true
    /// 随机模式下「兑现的那张签」。
    var plannedShuffleIndex: Int?

    func resolve(song: Song, quality: String, usePrefetch: Bool) async throws -> StreamInfo {
        calls.append(Call(
            songId: song.id,
            source: song.source,
            quality: quality,
            mediaId: song.mediaId ?? song.altId(for: quality),
            usePrefetch: usePrefetch
        ))
        if delay > 0 {
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
        // 命中预取：不再打网络，也不该让调用方看到第二次请求。
        if usePrefetch, let cached = prefetchCache.removeValue(forKey: song.id) {
            return StreamInfo(url: cached, quality: quality, bitrate: 320, ext: "mp3")
        }
        resolveCounts[song.id, default: 0] += 1
        if let loadError {
            self.loadError = nil
            throw loadError
        }
        return StreamInfo(url: urlBuilder(song.id), quality: quality, bitrate: 320, ext: "mp3")
    }

    func prefetchUpcoming(
        queue: [Song],
        currentIndex: Int,
        mode: PlaybackMode,
        quality: String,
        forceRefresh: Bool
    ) {
        prefetchCalls.append((currentIndex, quality, forceRefresh))
        guard prefetchResolves, mode != .repeatOne, queue.count > 1 else { return }
        var index = currentIndex
        for step in 1...StreamResolver.prefetchAhead {
            if mode == .shuffle {
                if let plannedShuffleIndex, step == 1 {
                    index = plannedShuffleIndex
                } else {
                    index = (currentIndex + step) % queue.count
                }
            } else {
                index = (index + 1) % queue.count
            }
            guard index != currentIndex, queue.indices.contains(index) else { return }
            let song = queue[index]
            guard prefetchCache[song.id] == nil else { continue }
            resolveCounts[song.id, default: 0] += 1
            prefetchCache[song.id] = urlBuilder(song.id)
        }
    }

    func takePlannedShuffleIndex() -> Int? {
        defer { plannedShuffleIndex = nil }
        return plannedShuffleIndex
    }

    func invalidatePrefetch() {
        plannedShuffleIndex = nil
        prefetchCache.removeAll()
    }

    func count(for songId: String) -> Int { resolveCounts[songId] ?? 0 }
}

/// 固定的歌词提供者。
@MainActor
final class FakeLyricProvider: LyricProviding {
    var raw: String = "[00:00.00]第一行\n[00:10.00]第二行"
    var error: Error?

    func lyric(for song: Song) async throws -> String {
        if let error { throw error }
        return raw
    }
}
