import SwiftUI

/// 设计令牌，逐项对应 Flutter 端的 `frontend/lib/app/theme.dart`。
/// 颜色用 sRGB 十六进制原值，避免两端取色出现偏差。
enum DesignTokens {

    // MARK: - 品牌色

    static let brand = Color(hex: 0xFF7A45)
    static let brandAlt = Color(hex: 0xFF4D8D)
    static let violet = Color(hex: 0x7C6BFF)
    static let mint = Color(hex: 0x35D6A4)
    static let amber = Color(hex: 0xFFC24B)

    static let sunset = [Color(hex: 0xFF9A5C), Color(hex: 0xFF4D8D)]
    static let dusk = [Color(hex: 0x7C6BFF), Color(hex: 0x35D6A4)]

    // MARK: - 深色

    static let darkBg = Color(hex: 0x0A0A0D)
    static let darkSurfaceLow = Color(hex: 0x131318)
    static let darkSurface = Color(hex: 0x191920)
    static let darkSurfaceHigh = Color(hex: 0x22222B)
    static let darkSurfaceHighest = Color(hex: 0x2C2C37)
    static let darkOnSurface = Color(hex: 0xF3F3F7)
    static let darkOnSurfaceVariant = Color(hex: 0x9E9EAD)
    static let darkOutline = Color(hex: 0x3A3A46)
    static let darkOutlineVariant = Color(hex: 0x26262F)

    // MARK: - 浅色

    static let lightBg = Color(hex: 0xF7F7FA)
    static let lightSurfaceLow = Color(hex: 0xFFFFFF)
    static let lightSurface = Color(hex: 0xF1F1F5)
    static let lightSurfaceHigh = Color(hex: 0xE9E9EF)
    static let lightSurfaceHighest = Color(hex: 0xE0E0E8)
    static let lightOnSurface = Color(hex: 0x111114)
    static let lightOnSurfaceVariant = Color(hex: 0x6E6E7A)
    static let lightOutline = Color(hex: 0xD8D8E0)
    static let lightOutlineVariant = Color(hex: 0xE7E7EE)

    // MARK: - 圆角（对应 SolaraRadius）

    enum Radius {
        static let card: CGFloat = 18
        static let tile: CGFloat = 14
        static let thumb: CGFloat = 10
        static let sheet: CGFloat = 26
    }

    // MARK: - 取色规则（对应 SolaraColors.vivid / onAccent）

    /// 封面取色后做饱和度与亮度收敛，避免灰封面把品牌色洗掉。
    static func vivid(_ color: Color, fallback: Color = brand) -> Color {
        let hsl = HSL(color)
        guard hsl.saturation >= 0.22 else { return fallback }
        let s = min(max(hsl.saturation, 0.45), 0.95)
        let l = min(max(hsl.lightness, 0.52), 0.72)
        return HSL(hue: hsl.hue, saturation: s, lightness: l).color
    }

    /// 强调色上的文字颜色，对应 `ThemeData.estimateBrightnessForColor`。
    static func onAccent(_ accent: Color) -> Color {
        luminance(of: accent) > 0.5 ? Color(hex: 0x1A1005) : .white
    }

    static func luminance(of color: Color) -> Double {
        let rgb = RGB(color)
        func channel(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb.r) + 0.7152 * channel(rgb.g) + 0.0722 * channel(rgb.b)
    }
}

// MARK: - 颜色分量工具

struct RGB {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// 打包成 `Color(hex:)` 需要的 0xRRGGBB。
    var hex: UInt32 {
        let ri = UInt32(max(0, min(1, r)) * 255)
        let gi = UInt32(max(0, min(1, g)) * 255)
        let bi = UInt32(max(0, min(1, b)) * 255)
        return ri << 16 | gi << 8 | bi
    }

    init(_ color: Color) {
        #if canImport(UIKit)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        r = Double(red); g = Double(green); b = Double(blue)
        #elseif canImport(AppKit)
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        r = Double(ns.redComponent); g = Double(ns.greenComponent); b = Double(ns.blueComponent)
        #else
        r = 0; g = 0; b = 0
        #endif
    }
}

struct HSL {
    var hue: Double
    var saturation: Double
    var lightness: Double

    init(hue: Double, saturation: Double, lightness: Double) {
        self.hue = hue
        self.saturation = saturation
        self.lightness = lightness
    }

    init(rgb: RGB) {
        let maxV = max(rgb.r, rgb.g, rgb.b)
        let minV = min(rgb.r, rgb.g, rgb.b)
        let delta = maxV - minV
        self.lightness = (maxV + minV) / 2
        if delta == 0 {
            self.hue = 0
            self.saturation = 0
        } else {
            self.saturation = self.lightness > 0.5
                ? delta / (2 - maxV - minV)
                : delta / (maxV + minV)
            var h: Double
            switch maxV {
            case rgb.r: h = ((rgb.g - rgb.b) / delta).truncatingRemainder(dividingBy: 6)
            case rgb.g: h = (rgb.b - rgb.r) / delta + 2
            default: h = (rgb.r - rgb.g) / delta + 4
            }
            h /= 6
            if h < 0 { h += 1 }
            self.hue = h
        }
    }

    init(_ color: Color) {
        self.init(rgb: RGB(color))
    }

    var color: Color {
        if saturation == 0 {
            return Color(red: lightness, green: lightness, blue: lightness)
        }
        let q = lightness < 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
        let p = 2 * lightness - q
        return Color(
            red: Self.hueToRGB(p: p, q: q, t: hue + 1.0 / 3),
            green: Self.hueToRGB(p: p, q: q, t: hue),
            blue: Self.hueToRGB(p: p, q: q, t: hue - 1.0 / 3)
        )
    }

    private static func hueToRGB(p: Double, q: Double, t: Double) -> Double {
        var t = t
        if t < 0 { t += 1 }
        if t > 1 { t -= 1 }
        if t < 1.0 / 6 { return p + (q - p) * 6 * t }
        if t < 1.0 / 2 { return q }
        if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
        return p
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}
