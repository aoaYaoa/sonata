import Foundation

/// 搜索结果状态机，对应 `frontend/lib/domain/state/search_state.dart`。
///
/// 关键行为（计划任务 1 第 4 条）：输入变更后取消旧任务，并用请求代次
/// 丢弃迟到响应 —— 否则快速输入时会看到上一个关键词的结果闪回。
@MainActor
final class SearchModel: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published private(set) var results: [Song] = []
    @Published private(set) var state: LoadState = .idle
    @Published private(set) var page = 1
    @Published private(set) var hasMore = false
    @Published var keyword = ""
    @Published var source: String = "netease"
    /// 搜索历史词，最新在前，上限 20 条（对齐 Flutter `SearchState.history`）。
    @Published private(set) var history: [String] = []
    /// 是否已经发起过至少一次搜索，用于首页「空关键词 + 未搜索」时不显示结果区。
    @Published private(set) var searched = false

    private let repository: SolaraRepository
    private let store: LocalStateStore?
    private var generation = 0
    private var runningTask: Task<Void, Never>?

    init(repository: SolaraRepository, store: LocalStateStore? = nil) {
        self.repository = repository
        self.store = store
        self.history = store?.load()?.searchHistory ?? []
    }

    // MARK: - 搜索历史

    func loadHistory(_ items: [String]) {
        history = items
    }

    private func addHistory(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = history.filter { $0 != trimmed }
        updated.insert(trimmed, at: 0)
        history = Array(updated.prefix(20))
        persistHistory()
    }

    func removeHistory(_ keyword: String) {
        history.removeAll { $0 == keyword }
        persistHistory()
    }

    func clearHistory() {
        history = []
        persistHistory()
    }

    private func persistHistory() {
        guard let store, var snapshot = store.load() else { return }
        snapshot.searchHistory = history
        snapshot.updatedAt = Date()
        store.save(snapshot)
    }

    func search(keyword: String, source: String, reset: Bool = true) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        self.keyword = keyword
        self.source = source
        runningTask?.cancel()
        generation += 1
        let token = generation

        guard !trimmed.isEmpty else {
            results = []
            state = .idle
            hasMore = false
            searched = false
            return
        }

        if reset {
            results = []
            page = 1
            addHistory(trimmed)
        }
        searched = true
        state = .loading
        let pageToLoad = reset ? 1 : page + 1

        runningTask = Task { [weak self] in
            guard let self else { return }
            do {
                let songs = try await self.repository.search(
                    keyword: trimmed,
                    source: source,
                    count: 20,
                    page: pageToLoad
                )
                guard !Task.isCancelled, token == self.generation else { return }
                self.results = reset ? songs : self.results + songs
                self.page = pageToLoad
                self.hasMore = songs.count >= 20
                self.state = .loaded
            } catch is CancellationError {
                // 主动取消不回写状态。
            } catch {
                guard token == self.generation else { return }
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    func loadMoreIfNeeded(currentSong: Song) {
        guard hasMore, state == .loaded else { return }
        guard results.suffix(3).contains(where: { $0.identity == currentSong.identity }) else { return }
        search(keyword: keyword, source: source, reset: false)
    }

    /// 清掉结果但保留音源与历史（对齐 Flutter `clearResults()`）。
    func clear() {
        runningTask?.cancel()
        generation += 1
        keyword = ""
        results = []
        state = .idle
        hasMore = false
        searched = false
    }
}
