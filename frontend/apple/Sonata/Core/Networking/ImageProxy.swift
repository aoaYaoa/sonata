import Foundation

/// 封面地址改写，对应 `frontend/lib/services/image_headers.dart` 的 `proxyImageUrl`。
///
/// 需要走 `/imgproxy` 的原因分三类：
///  1. 图床校验 Referer（网易云、B站），直连 403；
///  2. 地址是 http，iOS 的 ATS 直接拦（腾讯 `y.gtimg.cn` 常给 http）；
///  3. 域名境内被墙（`ytimg.com` / `jamendo.com`）。
/// 这里的 host 清单必须与后端 `IMG_PROXY_ALLOWED_HOSTS` 对齐，否则 imgproxy 回 400。
enum ImageProxy {
    private static let proxiedSuffixes = [
        ".music.126.net",
        ".163.com",
        ".qq.com",
        ".gtimg.cn",
        ".kugou.com",
        ".hdslb.com",
        ".ytimg.com",
        ".jamendo.com",
    ]

    static func proxyImageURL(_ raw: String, baseURL: String = AppConfig.baseUrl) -> String {
        guard let host = URL(string: raw)?.host else { return raw }
        guard proxiedSuffixes.contains(where: { host.hasSuffix($0) }) else { return raw }
        let encoded = raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? raw
        return "\(baseURL)/imgproxy?url=\(encoded)"
    }

    /// 把榜单/歌单封面换成指定尺寸再代理。
    ///
    /// 各家图床的尺寸写法不同，认不出的 host 原样返回让 CDN 自己决定：
    /// - 网易云 `?param=400y400`；
    /// - 酷狗路径里的 `/mcommon/240/` 段就是尺寸；
    /// - 腾讯文件名里的 `R500x500` 只有 150/300/500 三档存在，必须就近吸附；
    /// - B站后缀 `@320w_320h_1c.webp`，比原图小两个数量级。
    static func sizedCoverURL(_ raw: String, size: Int = 400) -> String {
        guard !raw.isEmpty, let url = URL(string: raw), let host = url.host else { return raw }
        var out = raw

        if host.hasSuffix(".music.126.net") || host.hasSuffix(".163.com") {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            var items = components?.queryItems?.filter { $0.name != "param" } ?? []
            items.append(URLQueryItem(name: "param", value: "\(size)y\(size)"))
            components?.queryItems = items
            out = components?.url?.absoluteString ?? raw
        } else if host.hasSuffix(".kugou.com") {
            out = raw.replacingOccurrences(
                of: "/(?:mcommon|stdmusic)/\\d+/",
                with: "/mcommon/\(size)/",
                options: .regularExpression
            )
        } else if host.hasSuffix(".gtimg.cn") {
            let snapped = size >= 500 ? 500 : (size >= 300 ? 300 : 150)
            out = raw.replacingOccurrences(
                of: "R\\d+x\\d+",
                with: "R\(snapped)x\(snapped)",
                options: .regularExpression
            )
        } else if host.hasSuffix(".hdslb.com") {
            let snapped = size <= 240 ? 240 : (size <= 320 ? 320 : 480)
            out = "\(raw)@\(snapped)w_\(snapped)h_1c.webp"
        } else if host.hasSuffix(".jamendo.com") {
            // Jamendo 电台图是静态文件名，没有 width 参数可改，交给 CDN。
            if raw.contains("width=") {
                out = raw.replacingOccurrences(
                    of: "width=\\d+",
                    with: "width=\(size)",
                    options: .regularExpression
                )
            }
        }
        return proxyImageURL(out)
    }
}
