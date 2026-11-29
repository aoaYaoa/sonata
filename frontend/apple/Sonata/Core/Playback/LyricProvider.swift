import Foundation

/// 歌词获取抽象，便于测试与本地歌曲走不同来源。
@MainActor
protocol LyricProviding: AnyObject {
    func lyric(for song: Song) async throws -> String
}

/// 生产实现：走 `/proxy?types=lyric`。
@MainActor
final class RemoteLyricProvider: LyricProviding {
    private let repository: SolaraRepository

    init(repository: SolaraRepository) {
        self.repository = repository
    }

    func lyric(for song: Song) async throws -> String {
        guard song.source != MusicSource.localId else { return "" }
        let id = song.lyricId.isEmpty ? song.id : song.lyricId
        return try await repository.fetchLyric(songId: id, source: song.source)
    }
}

/// LRC 解析，对应 `frontend/lib/services/lyric_parser.dart`。
enum LyricParser {
    /// 支持一行多个时间标签：`[00:12.34][00:56.78]歌词`。
    static func parse(_ raw: String) -> [LyricLine] {
        guard !raw.isEmpty else { return [] }
        var lines: [LyricLine] = []
        let pattern = try? NSRegularExpression(pattern: "\\[(\\d{1,2}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]")
        for line in raw.split(whereSeparator: \.isNewline) {
            let text = String(line)
            guard let regex = pattern else { break }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex.matches(in: text, range: nsRange)
            guard !matches.isEmpty else { continue }
            let content = regex.stringByReplacingMatches(in: text, range: nsRange, withTemplate: "").trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard match.numberOfRanges >= 3,
                      let minuteRange = Range(match.range(at: 1), in: text),
                      let secondRange = Range(match.range(at: 2), in: text),
                      let minutes = Int(text[minuteRange]),
                      let seconds = Int(text[secondRange])
                else { continue }
                var millis = 0
                if match.numberOfRanges >= 4, let msRange = Range(match.range(at: 3), in: text) {
                    let raw = String(text[msRange])
                    let padded = raw.count == 1 ? raw + "00" : (raw.count == 2 ? raw + "0" : raw)
                    millis = Int(padded) ?? 0
                }
                let timeMs = minutes * 60_000 + seconds * 1000 + millis
                lines.append(LyricLine(timeMs: timeMs, text: content))
            }
        }
        return lines.sorted { $0.timeMs < $1.timeMs }
    }

    /// 当前应高亮的行号；没有匹配返回 nil。
    static func activeIndex(in lines: [LyricLine], at position: TimeInterval) -> Int? {
        guard position.isFinite, position >= 0 else { return nil }
        return lines.lastIndex { TimeInterval($0.timeMs) / 1000 <= position }
    }
}
