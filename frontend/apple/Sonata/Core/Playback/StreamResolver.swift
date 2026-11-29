import Foundation

/// 取流服务抽象，便于测试注入固定地址。
@MainActor
protocol StreamResolving: AnyObject {
    /// 解析出可播放地址（已完成代理转换）。`usePrefetch = false` 时跳过预取缓存。
    func resolve(song: Song, quality: String, usePrefetch: Bool) async throws -> StreamInfo
    /// 预取队列里当前曲之后的两首。后台行为，失败不影响播放。
    func prefetchUpcoming(
        queue: [Song],
        currentIndex: Int,
        mode: PlaybackMode,
        quality: String,
        forceRefresh: Bool
    )
    /// 随机模式下「已经预取好的那一首」的下标。取一次即消费。
    func takePlannedShuffleIndex() -> Int?
    /// 队列或档位变了，旧预备项作废。
    func invalidatePrefetch()
}

/// 生产实现：走 `SolaraRepository.fetchStream`，档位规划与代理判定交给 `StreamPlanner`。
///
/// 预取策略对齐 `frontend/lib/services/player_controller.dart`：
/// - 往后预取 2 首（`_preloadAhead = 2`）；
/// - 缓存 10 分钟过期、最多 8 条（`_preloadTtl` / `_preloadMaxEntries`）；
/// - 命中即删（直链是带时效的签名，留着下次也会 403）；
/// - 随机模式先抽签再预取，切歌时兑现这张签，避免白取。
@MainActor
final class StreamResolver: StreamResolving {
    private struct Prefetched {
        var info: StreamInfo
        var at: Date
    }

    private let repository: SolaraRepository
    private var prefetched: [String: Prefetched] = [:]
    private var inFlight: Set<String> = []
    private var plannedShuffleIndex: Int?

    static let prefetchAhead = 2
    static let prefetchTTL: TimeInterval = 10 * 60
    static let prefetchMaxEntries = 8

    init(repository: SolaraRepository) {
        self.repository = repository
    }

    func resolve(song: Song, quality: String, usePrefetch: Bool = true) async throws -> StreamInfo {
        if StreamPlanner.isDirect(song: song) {
            return try directStream(for: song)
        }

        let plan = StreamPlanner.plan(for: song, requested: quality)
        let key = StreamPlanner.cacheKey(song: song, plan: plan)
        if usePrefetch, let cached = takePrefetched(key) {
            return playable(cached, for: song)
        }

        let info = try await repository.fetchStream(
            songId: song.id,
            source: song.source,
            quality: plan.quality,
            mediaId: plan.mediaId
        )
        return playable(info, for: song)
    }

    // MARK: - 预取

    func prefetchUpcoming(
        queue: [Song],
        currentIndex: Int,
        mode: PlaybackMode,
        quality: String,
        forceRefresh: Bool = false
    ) {
        guard !queue.isEmpty else { return }
        // 单曲循环永远重播同一首，预取后面没有意义。
        if mode == .repeatOne { return }
        guard queue.indices.contains(currentIndex) else { return }

        prune()

        var index = currentIndex
        for step in 1...Self.prefetchAhead {
            if mode == .shuffle {
                guard queue.count > 1 else { return }
                if step == 1 {
                    plannedShuffleIndex = pickRandomIndex(count: queue.count, excluding: currentIndex)
                    index = plannedShuffleIndex ?? currentIndex
                } else {
                    index = pickRandomIndex(count: queue.count, excluding: currentIndex) ?? currentIndex
                }
            } else {
                index = (index + 1) % queue.count
            }
            if index == currentIndex { return }

            let song = queue[index]
            guard !StreamPlanner.isDirect(song: song) else { continue }

            let plan = StreamPlanner.plan(for: song, requested: quality)
            let key = StreamPlanner.cacheKey(song: song, plan: plan)
            if inFlight.contains(key) { continue }
            if prefetched[key] != nil {
                if !forceRefresh { continue }
                prefetched.removeValue(forKey: key)
            }

            inFlight.insert(key)
            Task { [weak self] in
                defer { self?.inFlight.remove(key) }
                guard let self else { return }
                guard let info = try? await self.repository.fetchStream(
                    songId: song.id,
                    source: song.source,
                    quality: plan.quality,
                    mediaId: plan.mediaId
                ) else {
                    // 预取失败不影响播放：真正切过去时还会再取一次。
                    return
                }
                self.prefetched[key] = Prefetched(info: info, at: Date())
                self.prune()
            }
        }
    }

    func takePlannedShuffleIndex() -> Int? {
        defer { plannedShuffleIndex = nil }
        return plannedShuffleIndex
    }

    func invalidatePrefetch() {
        prefetched.removeAll()
        plannedShuffleIndex = nil
    }

    // MARK: - 内部

    private func takePrefetched(_ key: String) -> StreamInfo? {
        guard let entry = prefetched.removeValue(forKey: key) else { return nil }
        guard Date().timeIntervalSince(entry.at) <= Self.prefetchTTL else { return nil }
        return entry.info
    }

    private func prune() {
        guard !prefetched.isEmpty else { return }
        let now = Date()
        prefetched = prefetched.filter { now.timeIntervalSince($0.value.at) <= Self.prefetchTTL }
        while prefetched.count > Self.prefetchMaxEntries {
            guard let oldest = prefetched.min(by: { $0.value.at < $1.value.at }) else { break }
            prefetched.removeValue(forKey: oldest.key)
        }
    }

    private func pickRandomIndex(count: Int, excluding current: Int) -> Int? {
        guard count > 1 else { return count == 1 ? 0 : nil }
        var candidate = Int.random(in: 0..<count)
        if candidate == current {
            candidate = (candidate + 1) % count
        }
        return candidate
    }

    /// 本地文件与 Jamendo 直链不需要向后端取流。
    private func directStream(for song: Song) throws -> StreamInfo {
        if song.source == MusicSource.localId {
            let raw = song.urlId.hasPrefix("file://") ? song.urlId : "file://\(song.urlId)"
            guard !song.urlId.isEmpty else {
                throw InvalidResponseError(detail: "本地文件路径缺失")
            }
            return StreamInfo.from(url: raw)
        }
        return StreamInfo.from(url: song.urlId)
    }

    /// 回执里的 url 可能是需要 Referer 或只有 http 的直链，统一过一遍代理判定。
    private func playable(_ info: StreamInfo, for song: Song) -> StreamInfo {
        var adjusted = info
        adjusted.url = StreamPlanner.playableURL(source: song.source, raw: info.url)
        return adjusted
    }
}

/// 队列里的一项：既有歌曲，也有「为它解析出来的地址」。
struct QueueEntry: Identifiable, Hashable {
    var song: Song
    var id: String { song.identity }
}
