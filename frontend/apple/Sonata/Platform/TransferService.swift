import Foundation
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// 下载与列表导入导出，对应 `frontend/lib/services/download_service.dart` 与
/// `import_export_service.dart`。
///
/// 差别在于平台落点：iOS 走「共享/存储到文件」，macOS 走 `NSSavePanel`；
/// 文件名与后缀规则两端共用，避免同一首歌下出两个不同扩展名的文件。
@MainActor
enum TransferService {
    // MARK: - 下载

    /// 下载当前歌曲到用户选定位置。返回最终落盘路径，取消则返回 nil。
    ///
    /// 后缀由 `StreamInfo.fileExtension` 决定：酷狗无损是真 flac、QQ 免费曲是 m4a，
    /// 一律写 .mp3 会存成打不开的文件（Flutter 端注释同样强调这点）。
    static func download(
        song: Song,
        quality: String,
        repository: SolaraRepository
    ) async throws -> URL? {
        let stream = try await repository.fetchStream(
            songId: song.id,
            source: song.source,
            quality: quality,
            mediaId: song.altId(for: quality) ?? song.mediaId
        )
        // 与播放器同一套判定：B站/YouTube 要 Referer，酷狗 http 直链会被 403。
        let downloadURL = StreamPlanner.playableURL(source: song.source, raw: stream.url)
        guard let url = URL(string: downloadURL) else {
            throw InvalidResponseError(detail: "下载地址无效")
        }

        let effectiveQuality = stream.quality.isEmpty ? quality : stream.quality
        let name = "\(song.name)-\(song.artist)-\(effectiveQuality).\(stream.fileExtension)"

        let (data, _) = try await URLSession.shared.data(from: url)
        guard let destination = try await saveLocation(suggestedName: name) else { return nil }
        try data.write(to: destination, options: .atomic)
        return destination
    }

    /// 让用户挑一个保存位置。iOS 用文档选择器，macOS 用保存面板。
    static func saveLocation(suggestedName: String) async throws -> URL? {
        #if os(macOS)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        let response = panel.runModal()
        return response == .OK ? panel.url : nil
        #else
        // iOS 没有「另存为」，落进 App 的 Documents（已开 UIFileSharingEnabled，
        // 用户可以在「文件」App 里取走）。
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent(suggestedName)
        #endif
    }

    // MARK: - 列表导入导出

    /// 导出文件的默认名，与 Flutter 端一致。
    static func exportFileName() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        return "sonata-songs-\(f.string(from: Date())).json"
    }

    static func readSongs(from url: URL) throws -> [Song] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([Song].self, from: data)
    }

    static let songListType: [UTType] = [.json]

}
