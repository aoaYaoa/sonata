import SwiftUI

/// 封面加载。走 `/proxy?types=pic` 的相对地址，统一 300px 缩略。
struct RemoteImageView: View {
    private let url: URL?
    private let song: Song?
    private let placeholderSymbol: String

    @EnvironmentObject private var env: AppEnvironment
    @State private var image: PlatformImage?

    init(url: URL?, placeholderSymbol: String = "music.note") {
        self.url = url
        self.song = nil
        self.placeholderSymbol = placeholderSymbol
    }

    init(song: Song?, placeholderSymbol: String = "music.note") {
        self.url = nil
        self.song = song
        self.placeholderSymbol = placeholderSymbol
    }

    var body: some View {
        Color.clear.overlay {
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [DesignTokens.violet.opacity(0.35), DesignTokens.brandAlt.opacity(0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: placeholderSymbol)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.thumb, style: .continuous))
        .task(id: url) { await load() }
        .task(id: song) {
            guard url == nil else { return }
            image = nil
            guard let song else { return }
            let loaded = await ArtworkProvider.image(for: song, repository: env.repository)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }

    private func load() async {
        guard let url else { return }
        image = nil
        if let cached = ImageCache.shared.image(for: url) {
            image = cached
            return
        }
        do {
            guard let requestURL = URL(string: ImageProxy.proxyImageURL(url.absoluteString)),
                  let scheme = requestURL.scheme, ["https", "http"].contains(scheme),
                  requestURL.host != nil else { return }
            let (data, response) = try await URLSession.shared.data(from: requestURL)
            guard !Task.isCancelled, let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode), let decoded = PlatformImage(data: data) else { return }
            ImageCache.shared.store(decoded, for: url)
            image = decoded
        } catch { return }
    }
}

/// 极小内存缓存，避免滚动时反复解码同一张封面。
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, PlatformImage>()
    private let lock = NSLock()
    private var keys: Set<NSURL> = []

    private init() {
        cache.countLimit = 200
    }

    func image(for url: URL) -> PlatformImage? { cache.object(forKey: url as NSURL) }

    func store(_ image: PlatformImage, for url: URL) {
        let key = url as NSURL
        cache.setObject(image, forKey: key)
        lock.lock()
        keys.insert(key)
        lock.unlock()
    }

    func clear() {
        cache.removeAllObjects()
        lock.lock()
        keys.removeAll()
        lock.unlock()
    }

    /// 与 Flutter 的 `imageCache.currentSize` 对应：当前缓存了多少张封面。
    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return keys.count
    }
}

#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
extension Image {
    init(platformImage: PlatformImage) { self.init(uiImage: platformImage) }
}
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
extension Image {
    init(platformImage: PlatformImage) { self.init(nsImage: platformImage) }
}
#endif
