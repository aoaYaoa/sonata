import Foundation

/// 资料库：收藏、自建歌单、历史、本地歌曲。对应
/// `frontend/lib/domain/state/favorites_state.dart`、`playlist_state.dart`、
/// `history_state.dart`、`local_songs_state.dart`。
@MainActor
final class LibraryStore: ObservableObject {
    struct Playlist: Identifiable, Codable, Hashable {
        var id: String
        var name: String
        var createdAt: Date
        var songs: [Song]

        // Song 不是 Codable 友好的结构（它有自定义 init(from:)），这里用 JSON 中间层。
        enum CodingKeys: String, CodingKey { case id, name, createdAt, songs }

        init(id: String, name: String, createdAt: Date = Date(), songs: [Song] = []) {
            self.id = id
            self.name = name
            self.createdAt = createdAt
            self.songs = songs
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date(timeIntervalSince1970: 0)
            let raw = (try? c.decode([[String: AnyCodableValue]].self, forKey: .songs)) ?? []
            songs = raw.compactMap { Song.from(json: $0.mapValues(\.anyValue)) }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(name, forKey: .name)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encode(songs.map { Self.payload($0) }, forKey: .songs)
        }

        static func payload(_ song: Song) -> [String: AnyCodableValue] {
            var dict: [String: Any] = [
                "id": song.id,
                "name": song.name,
                "artist": song.artist,
                "album": song.album,
                "pic_id": song.picId,
                "url_id": song.urlId,
                "lyric_id": song.lyricId,
                "source": song.source,
            ]
            if let v = song.picUrl { dict["pic_url"] = v }
            if let v = song.mvId { dict["mv_id"] = v }
            if let v = song.mediaId { dict["media_id"] = v }
            if !song.altIds.isEmpty { dict["alt_ids"] = song.altIds }
            return dict.mapValues { AnyCodableValue.wrap($0) }
        }
    }

    @Published private(set) var favorites: [Song] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var history: [Song] = []
    @Published private(set) var localSongs: [Song] = []

    private let store: LocalStateStore
    private var favoritesUpdatedAt = Date(timeIntervalSince1970: 0)
    private var playlistsUpdatedAt = Date(timeIntervalSince1970: 0)
    private var historyUpdatedAt = Date(timeIntervalSince1970: 0)
    private var localUpdatedAt = Date(timeIntervalSince1970: 0)

    var onLibraryChanged: (() -> Void)?

    init(store: LocalStateStore) {
        self.store = store
        loadFromDisk()
    }

    // MARK: - 收藏

    var favoriteIdentities: Set<String> { Set(favorites.map(\.identity)) }

    func isFavorite(_ song: Song) -> Bool { favoriteIdentities.contains(song.identity) }

    func toggleFavorite(_ song: Song) {
        if let index = favorites.firstIndex(where: { $0.identity == song.identity }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(song, at: 0)
        }
        touchFavorites()
    }

    // MARK: - 歌单

    @discardableResult
    func createPlaylist(name: String) -> Playlist {
        let playlist = Playlist(id: UUID().uuidString, name: name)
        playlists.append(playlist)
        touchPlaylists()
        return playlist
    }

    func deletePlaylist(id: String) {
        playlists.removeAll { $0.id == id }
        touchPlaylists()
    }

    func renamePlaylist(id: String, to name: String) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].name = name
        touchPlaylists()
    }

    func add(_ song: Song, toPlaylist id: String) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        guard !playlists[index].songs.contains(where: { $0.identity == song.identity }) else { return }
        playlists[index].songs.append(song)
        touchPlaylists()
    }

    func remove(_ song: Song, fromPlaylist id: String) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].songs.removeAll { $0.identity == song.identity }
        touchPlaylists()
    }

    func playlist(id: String) -> Playlist? { playlists.first { $0.id == id } }

    // MARK: - 历史

    func recordHistory(_ song: Song) {
        history.removeAll { $0.identity == song.identity }
        history.insert(song, at: 0)
        if history.count > 200 { history.removeLast(history.count - 200) }
        touchHistory()
    }

    func clearHistory() {
        history.removeAll()
        touchHistory()
    }

    // MARK: - 本地歌曲

    func setLocalSongs(_ songs: [Song]) {
        localSongs = songs
        touchLocal()
    }

    func addLocalSongs(_ songs: [Song]) {
        for song in songs where !localSongs.contains(where: { $0.identity == song.identity }) {
            localSongs.append(song)
        }
        touchLocal()
    }

    func removeLocalSong(_ song: Song) {
        localSongs.removeAll { $0.identity == song.identity }
        touchLocal()
    }

    // MARK: - 持久化

    private func touchFavorites() {
        favoritesUpdatedAt = Date()
        persist()
        onLibraryChanged?()
    }

    private func touchPlaylists() {
        playlistsUpdatedAt = Date()
        persist()
        onLibraryChanged?()
    }

    private func touchHistory() {
        historyUpdatedAt = Date()
        persist()
        onLibraryChanged?()
    }

    private func touchLocal() {
        localUpdatedAt = Date()
        persist()
        onLibraryChanged?()
    }

    private func persist() {
        var snapshot = store.load() ?? LocalStateStore.Snapshot(
            version: 1,
            updatedAt: Date(),
            queue: nil,
            favorites: nil,
            settings: nil,
            localSongs: nil,
            playlists: nil,
            history: nil,
            playback: nil
        )
        snapshot.updatedAt = Date()
        snapshot.favorites = LocalStateStore.FavoritesState(
            updatedAt: favoritesUpdatedAt,
            songs: favorites.map(Self.payload)
        )
        snapshot.playlists = LocalStateStore.PlaylistsState(
            updatedAt: playlistsUpdatedAt,
            playlists: playlists.map { playlist in
                LocalStateStore.PlaylistPayload(
                    id: playlist.id,
                    name: playlist.name,
                    createdAt: playlist.createdAt,
                    songs: playlist.songs.map(Self.payload)
                )
            }
        )
        snapshot.history = LocalStateStore.HistoryState(
            updatedAt: historyUpdatedAt,
            songs: history.map(Self.payload)
        )
        snapshot.localSongs = LocalStateStore.LocalSongsState(
            updatedAt: localUpdatedAt,
            songs: localSongs.map(Self.payload)
        )
        store.save(snapshot)
    }

    /// 云同步把远端数据合并落盘后，用它把内存里的收藏/歌单/历史/本地音乐刷新过来。
    /// 只重读，不写回，避免把刚写下去的 updatedAt 覆盖成 now。
    func reloadFromDisk() {
        loadFromDisk()
        objectWillChange.send()
    }

    private func loadFromDisk() {
        guard let snapshot = store.load() else { return }
        if let state = snapshot.favorites {
            favoritesUpdatedAt = state.updatedAt
            favorites = state.songs.compactMap { Song.from(json: $0.mapValues(\.anyValue)) }
        }
        if let state = snapshot.playlists {
            playlistsUpdatedAt = state.updatedAt
            playlists = state.playlists.compactMap { payload in
                let songs = payload.songs.compactMap { Song.from(json: $0.mapValues(\.anyValue)) }
                return Playlist(id: payload.id, name: payload.name, createdAt: payload.createdAt, songs: songs)
            }
        }
        if let state = snapshot.history {
            historyUpdatedAt = state.updatedAt
            history = state.songs.compactMap { Song.from(json: $0.mapValues(\.anyValue)) }
        }
        if let state = snapshot.localSongs {
            localUpdatedAt = state.updatedAt
            localSongs = state.songs.compactMap { Song.from(json: $0.mapValues(\.anyValue)) }
        }
    }

    private static func payload(_ song: Song) -> [String: AnyCodableValue] {
        Playlist.payload(song)
    }

    /// 供迁移与云同步复用的「歌曲 → 存储 payload」入口。
    nonisolated static func storagePayload(_ song: Song) -> [String: AnyCodableValue] {
        Playlist.payload(song)
    }
}
