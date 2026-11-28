import Flutter
import Foundation
import UniformTypeIdentifiers

final class AudioSpectrumChannel {
  private var jobs: [Int: Task<Data, Error>] = [:]
  private static let maximumBytes = 96 * 1024 * 1024

  func register(on messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "com.uonoe.solara/audio_spectrum", binaryMessenger: messenger)
      .setMethodCallHandler { [self] call, result in
        switch call.method {
        case "analyze":
          guard let arguments = call.arguments as? [String: Any],
                let id = arguments["id"] as? Int,
                let source = arguments["url"] as? String,
                let url = URL(string: source),
                ["file", "https", "http"].contains(url.scheme ?? "") else {
            result(nil)
            return
          }
          let task = Task.detached(priority: .utility) { try await Self.analyze(url) }
          jobs[id]?.cancel()
          jobs[id] = task
          Task { @MainActor in
            let data = try? await task.value
            jobs.removeValue(forKey: id)
            result(data.map { FlutterStandardTypedData(bytes: $0) })
          }
        case "cancel":
          if let id = call.arguments as? Int { jobs.removeValue(forKey: id)?.cancel() }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private static func analyze(_ url: URL) async throws -> Data {
    if url.isFileURL { return try AudioSpectrumAnalyzer.analyze(url) }

    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForResource = 45
    configuration.urlCache = nil
    let session = URLSession(configuration: configuration)
    defer { session.finishTasksAndInvalidate() }
    let limit = DownloadLimit(bytes: Int64(maximumBytes))
    let (downloaded, response) = try await session.download(for: URLRequest(url: url), delegate: limit)
    defer { try? FileManager.default.removeItem(at: downloaded) }
    guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
          let bytes = try downloaded.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          bytes <= maximumBytes else { return Data() }
    try Task.checkCancellation()

    let mimeExtension = response.mimeType.flatMap { UTType(mimeType: $0)?.preferredFilenameExtension }
    let suggestedExtension = URL(fileURLWithPath: response.suggestedFilename ?? "").pathExtension
    let suffix = mimeExtension ?? (suggestedExtension.isEmpty ? url.pathExtension : suggestedExtension)
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let audioFile = suffix.isEmpty ? temporary : temporary.appendingPathExtension(suffix)
    try FileManager.default.moveItem(at: downloaded, to: audioFile)
    defer { try? FileManager.default.removeItem(at: audioFile) }
    return try AudioSpectrumAnalyzer.analyze(audioFile)
  }
}

private final class DownloadLimit: NSObject, URLSessionDownloadDelegate {
  private let bytes: Int64

  init(bytes: Int64) { self.bytes = bytes }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    if totalBytesWritten > bytes || totalBytesExpectedToWrite > bytes { downloadTask.cancel() }
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
