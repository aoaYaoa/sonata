import SwiftUI
import UniformTypeIdentifiers

/// 导出用的 JSON 文档。字段与 Flutter 的 `Song.toJson()` 一致，
/// 两个客户端的导出文件可以互相读回。
struct SongListDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(songs: [Song]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        data = try encoder.encode(songs)
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
