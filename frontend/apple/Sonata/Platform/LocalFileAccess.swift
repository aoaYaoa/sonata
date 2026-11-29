import Foundation
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// 本地文件访问。iOS 用沙盒文件 + 安全作用域书签；macOS 用文件面板 + 书签。
/// 对应 `frontend/lib/services/local_music_service.dart` 的平台部分。
enum LocalFileAccess {
    private static let bookmarkKey = "local.bookmarks"

    /// 文件选择器接受的内容类型。
    static let audioTypes: [UTType] = {
        var types: [UTType] = [.audio, .mp3, .wav, .aiff]
        if let m4a = UTType(filenameExtension: "m4a") { types.append(m4a) }
        if let flac = UTType(filenameExtension: "flac") { types.append(flac) }
        if let ogg = UTType(filenameExtension: "ogg") { types.append(ogg) }
        if let opus = UTType(filenameExtension: "opus") { types.append(opus) }
        return types
    }()

    /// 歌曲 → 本地文件 URL。本地歌曲的 `urlId` 存的是文件名（相对 Application Support/Music）。
    static func url(for song: Song) -> URL? {
        guard song.source == MusicSource.localId, !song.urlId.isEmpty else { return nil }
        if song.urlId.hasPrefix("file://") {
            return URL(string: song.urlId)
        }
        return musicDirectory.appendingPathComponent(song.urlId)
    }

    static var musicDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Sonata/Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 把选中的文件复制进沙盒，返回可直接播放的歌曲对象。
    static func importFile(at source: URL) -> Song? {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let destination = musicDirectory.appendingPathComponent(source.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            return nil
        }
        return song(for: destination)
    }

    static func song(for url: URL) -> Song {
        let name = url.deletingPathExtension().lastPathComponent
        return Song(
            id: url.lastPathComponent,
            name: name,
            artist: "本地",
            album: "",
            urlId: url.lastPathComponent,
            source: MusicSource.localId
        )
    }

    /// 扫描沙盒内已有的音频文件，用于冷启动恢复。
    static func scanLibrary() -> [Song] {
        let allowed: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "aiff", "ogg", "opus"]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: musicDirectory,
            includingPropertiesForKeys: nil
        ) else { return [] }
        return files
            .filter { allowed.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map(song(for:))
    }

    static func delete(_ song: Song) {
        guard let url = url(for: song) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
