import SwiftUI

#if canImport(UIKit)
import UIKit
import MediaPlayer
#elseif canImport(AppKit)
import AppKit
import MediaPlayer
#endif

@MainActor
enum ArtworkProvider {
    private static var requests: [URL: Task<PlatformImage?, Never>] = [:]

    static func image(for song: Song, repository: SolaraRepository) async -> PlatformImage? {
        let direct = song.picUrl.flatMap { URL(string: $0) }
        guard let key = direct ?? AppConfig.picProxyURL(picId: song.picId, source: song.source) else { return nil }
        if let cached = ImageCache.shared.image(for: key) { return cached }
        if let request = requests[key] { return await request.value }

        let request = Task<PlatformImage?, Never> {
            guard let data = try? await repository.fetchArtworkData(for: song),
                  let image = PlatformImage(data: data) else { return nil }
            ImageCache.shared.store(image, for: key)
            return image
        }
        requests[key] = request
        defer { requests.removeValue(forKey: key) }
        return await request.value
    }

    static func mediaArtwork(from image: PlatformImage) -> MPMediaItemArtwork {
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
