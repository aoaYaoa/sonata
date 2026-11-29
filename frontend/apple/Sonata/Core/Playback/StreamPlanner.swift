import Foundation

/// 取流前的「档位规划」与「代理判定」，逐项对应 `frontend/lib/services/player_controller.dart`
/// 的 `_resolveStreamPlan` 与 `_needsProxy`。
///
/// 单独抽出来的原因是这两段都是纯函数，测试不需要网络也不需要播放器。
enum StreamPlanner {
    /// 一次取流请求的完整计划：真正要请求的档位，以及要随请求带上的档位标识。
    struct Plan: Equatable {
        var quality: String
        var mediaId: String?
    }

    /// 决定这次该向哪个档位请求。
    ///
    /// `altIds` 是酷狗/QQ 这类「同一首歌不同档位有不同 hash」的音源才有的表：
    /// 指定档位拿不到时按由高到低的顺序退一档，而不是让后端自己猜（那会多一次反查）。
    static func plan(for song: Song, requested: String) -> Plan {
        let alt = song.altIds
        let want = requested.lowercased()

        if want == PlaybackQuality.auto {
            for tier in ["flac", "320", "128"] {
                if let id = alt[tier], !id.isEmpty {
                    return Plan(quality: tier, mediaId: id)
                }
            }
            // 没有 alt 表（老数据，或网易云/B站这类不区分档位 key 的源）时交给后端自己挑。
            return Plan(quality: PlaybackQuality.auto, mediaId: song.mediaId)
        }

        if alt.isEmpty {
            return Plan(quality: requested, mediaId: song.mediaId)
        }

        if let id = alt[want], !id.isEmpty {
            return Plan(quality: want, mediaId: id)
        }

        let fallbackOrder: [String]
        switch want {
        case "flac": fallbackOrder = ["320", "128"]
        case "320": fallbackOrder = ["128"]
        default: fallbackOrder = ["320", "flac"]
        }
        for tier in fallbackOrder {
            if let id = alt[tier], !id.isEmpty {
                return Plan(quality: tier, mediaId: id)
            }
        }
        return Plan(quality: "128", mediaId: alt["128"] ?? song.mediaId)
    }

    /// 这条直链是否必须经后端 `/proxy` 才能播。
    ///
    /// B站和 YouTube 的直链有 Referer 校验；酷狗老接口有一批只有 `http://`，
    /// iOS 的 ATS 会直接拦。三种情况都得走后端代理。
    static func needsProxy(source: String, url: String) -> Bool {
        guard url.hasPrefix("http") else { return false }
        if source == "bilibili" || source == "youtube" { return true }
        if source == "kugou" && url.hasPrefix("http://") { return true }
        return false
    }

    /// 把后端回执转成播放器能直接用的地址。
    static func playableURL(source: String, raw: String, baseURL: String = AppConfig.baseUrl) -> String {
        guard needsProxy(source: source, url: raw) else { return raw }
        let encoded = raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? raw
        return "\(baseURL)/proxy?url=\(encoded)"
    }

    /// 预取缓存键。档位与档位标识都要进 key：换档、换 mediaId 都是不同的直链。
    static func cacheKey(song: Song, plan: Plan) -> String {
        "\(song.source):\(song.id):\(plan.quality):\(plan.mediaId ?? "")"
    }

    /// 本地文件不需要取流。
    static func isDirect(song: Song) -> Bool {
        if song.source == MusicSource.localId { return true }
        // Jamendo 的 urlId 直接就是 MP3 地址。
        if song.source == "jamendo", song.urlId.hasPrefix("http") { return true }
        return false
    }
}
