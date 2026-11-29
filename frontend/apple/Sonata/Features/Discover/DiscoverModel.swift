import Foundation

/// 发现页状态，对应 `frontend/lib/domain/state/discover_state.dart`。
@MainActor
final class DiscoverModel: ObservableObject {
    @Published private(set) var leaderboards: [LeaderboardItem] = []
    @Published private(set) var source = "netease"
    @Published private(set) var loadingLeaderboards = false
    @Published private(set) var leaderboardError: String?

    @Published private(set) var songLists: [SongListItem] = []
    @Published private(set) var songListSource: String?
    @Published private(set) var songListTag = ""
    @Published private(set) var loadingSongLists = false
    @Published private(set) var loadingMoreSongLists = false
    @Published private(set) var songListError: String?

    private let repository: SolaraRepository
    private let pageSize = 30
    private var didLoadLeaderboards = false
    private var leaderboardTask: Task<Void, Never>?
    private var songListTask: Task<Void, Never>?
    private var songListPage = 0
    private var hasMoreSongLists = false

    init(repository: SolaraRepository) {
        self.repository = repository
    }

    func loadLeaderboards(source: String, force: Bool = false) async {
        guard !Task.isCancelled else { return }
        if self.source == source {
            if let leaderboardTask { return await leaderboardTask.value }
            if didLoadLeaderboards && !force { return }
        }
        leaderboardTask?.cancel()
        if self.source != source {
            self.source = source
            leaderboards = []
            didLoadLeaderboards = false
        }
        loadingLeaderboards = true
        leaderboardError = nil
        let task = Task {
            do {
                let results = try await repository.fetchLeaderboardList(source: source)
                guard !Task.isCancelled else { return }
                leaderboards = results
                didLoadLeaderboards = true
            } catch {
                guard !Task.isCancelled else { return }
                leaderboardError = error.localizedDescription
            }
            loadingLeaderboards = false
            leaderboardTask = nil
        }
        leaderboardTask = task
        await task.value
    }

    func loadSongLists(source: String, tag: String? = nil, force: Bool = false) async {
        guard !Task.isCancelled else { return }
        let selectedTag = tag ?? (source == songListSource ? songListTag : "")
        if songListSource == source && songListTag == selectedTag {
            if let songListTask, !force || loadingSongLists { return await songListTask.value }
            if songListPage > 0 && !force { return }
        } else {
            songListSource = source
            songListTag = selectedTag
            songLists = []
            songListPage = 0
            hasMoreSongLists = false
        }
        songListTask?.cancel()
        songListError = nil
        await fetchSongLists(source: source, tag: selectedTag, page: 1).value
    }

    func loadMoreSongLists(source: String, after itemID: String) {
        guard source == songListSource, itemID == songLists.last?.id,
              hasMoreSongLists, songListTask == nil else { return }
        fetchSongLists(source: source, tag: songListTag, page: songListPage + 1)
    }

    @discardableResult
    private func fetchSongLists(source: String, tag: String, page: Int) -> Task<Void, Never> {
        loadingSongLists = page == 1
        loadingMoreSongLists = page > 1
        let task = Task {
            do {
                let results = try await repository.fetchSongList(source: source, tag: tag, page: page, limit: pageSize)
                guard !Task.isCancelled else { return }
                if page == 1 {
                    songLists = results
                } else {
                    songLists.append(contentsOf: results)
                }
                songListPage = page
                hasMoreSongLists = results.count >= pageSize
            } catch {
                guard !Task.isCancelled else { return }
                if page == 1 { songListError = error.localizedDescription }
            }
            loadingSongLists = false
            loadingMoreSongLists = false
            songListTask = nil
        }
        songListTask = task
        return task
    }

    func leaderboardDetail(id: String, source: String, page: Int = 1) async throws -> [Song] {
        try await repository.fetchLeaderboardDetail(id: id, source: source, page: page, limit: 30)
    }

    func songListDetail(id: String, source: String, page: Int = 1) async throws -> [Song] {
        try await repository.fetchSongListDetail(id: id, source: source, page: page, limit: 30)
    }
}
