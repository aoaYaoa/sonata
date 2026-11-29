import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// 封面取色，对应 `frontend/lib/services/theme_controller.dart` 的 `ThemeController`。
///
/// Flutter 端用 `palette_generator`；这里直接扫像素做量化，规则保持一致：
/// 先按出现次数找出主色，再在调色板里挑一个「足够多、饱和度够、亮度居中」的颜色，
/// 挑不到就退回主色。播放页背景用这个颜色加渐变，封面换色时跟着换。
enum ArtworkColorExtractor {
    /// 与 Flutter 的 `artworkCacheWidth = 640` 对应：取色前先缩到 640 宽，
    /// 原图动辄 1000px 以上，全量采样纯属浪费。
    static let sampleWidth: CGFloat = 640

    /// 量化桶：每通道 4 位共 4096 桶。够细，也不至于让每个像素各成一桶。
    private static let bucketShift = 4

    /// 从图片数据取一个代表色。失败返回 nil，调用方保持上一个颜色。
    static func accentColor(from data: Data) -> Color? {
        guard let pixels = rgbSamples(from: data) else { return nil }
        return accentColor(fromSamples: pixels)
    }

    /// 从内存里的图片取色（播放页已经有一张解码好的封面时不必再解码一次）。
    static func accentColor(from image: PlatformImage) -> Color? {
        guard let pixels = rgbSamples(from: image) else { return nil }
        return accentColor(fromSamples: pixels)
    }

    // MARK: - 调色板挑选

    /// 输入是 `[r, g, b]` 的采样序列（0…255）。
    static func accentColor(fromSamples samples: [[UInt8]]) -> Color? {
        guard !samples.isEmpty else { return nil }

        var counts: [Int: Int] = [:]
        var sums: [Int: (r: Int, g: Int, b: Int)] = [:]
        for sample in samples {
            guard sample.count == 3 else { continue }
            let key = bucketKey(r: sample[0], g: sample[1], b: sample[2])
            counts[key, default: 0] += 1
            var acc = sums[key] ?? (0, 0, 0)
            acc.r += Int(sample[0]); acc.g += Int(sample[1]); acc.b += Int(sample[2])
            sums[key] = acc
        }
        guard let dominantEntry = counts.max(by: { $0.value < $1.value }) else { return nil }
        guard let dominant = average(sums[dominantEntry.key], count: dominantEntry.value) else {
            return nil
        }

        // 阈值与 Flutter 一致：出现次数 ≥ 主色的 8%，饱和度 ≥ 0.22，亮度 0.10…0.90。
        let threshold = max(1, Int(Double(dominantEntry.value) * 0.08))
        var best: (color: Color, score: Double)?
        for (key, count) in counts where count >= threshold {
            guard let rgb = average(sums[key], count: count) else { continue }
            let hsl = HSL(rgb: rgb)
            guard hsl.saturation >= 0.22, hsl.lightness >= 0.10, hsl.lightness <= 0.90 else {
                continue
            }
            // 用「数量 × 饱和度」当分数：既要有代表性，也要真的有色相。
            let score = Double(count) * hsl.saturation
            if best == nil || score > best!.score {
                best = (Color(hex: rgb.hex), score)
            }
        }
        return best?.color ?? Color(hex: dominant.hex)
    }

    // MARK: - 采样

    private static func bucketKey(r: UInt8, g: UInt8, b: UInt8) -> Int {
        (Int(r) >> bucketShift) << 8 | (Int(g) >> bucketShift) << 4 | (Int(b) >> bucketShift)
    }

    private static func average(_ sum: (r: Int, g: Int, b: Int)?, count: Int) -> RGB? {
        guard let sum, count > 0 else { return nil }
        return RGB(
            r: Double(sum.r) / Double(count) / 255,
            g: Double(sum.g) / Double(count) / 255,
            b: Double(sum.b) / Double(count) / 255
        )
    }

    private static func rgbSamples(from image: PlatformImage) -> [[UInt8]]? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let width = min(cgImage.width, Int(sampleWidth))
        guard width > 0 else { return nil }
        let height = max(1, Int(CGFloat(cgImage.height) * CGFloat(width) / CGFloat(cgImage.width)))

        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var samples: [[UInt8]] = []
        samples.reserveCapacity(width * height)
        var index = 0
        while index + 3 < buffer.count {
            // 全透明像素不参与统计，否则带透明边的封面会被黑边带偏。
            if buffer[index + 3] > 8 {
                samples.append([buffer[index], buffer[index + 1], buffer[index + 2]])
            }
            index += 4
        }
        return samples.isEmpty ? nil : samples
    }

    private static func rgbSamples(from data: Data) -> [[UInt8]]? {
        guard let image = PlatformImage(data: data) else { return nil }
        return rgbSamples(from: image)
    }

    private static func cgImage(from image: PlatformImage) -> CGImage? {
        #if canImport(UIKit)
        return image.cgImage
        #elseif canImport(AppKit)
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #else
        return nil
        #endif
    }
}
