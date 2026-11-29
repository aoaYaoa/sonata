import SwiftUI

extension View {
    /// 把 `AppEnvironment` 里的每个可观察对象都注入到视图树。
    ///
    /// 页面普遍用 `@EnvironmentObject` 取 `PlaybackStore` / `LibraryStore` 等，
    /// 只注入 `AppEnvironment` 本身是不够的 —— 少了这一层，任何页面都会在
    /// 首次求值时崩在 `No ObservableObject of type ... found`。
    func sonataEnvironment(_ env: AppEnvironment) -> some View {
        self
            .environmentObject(env)
            .environmentObject(env.settings)
            .environmentObject(env.library)
            .environmentObject(env.playback)
            .environmentObject(env.session)
            .environmentObject(env.sync)
            .environmentObject(env.search)
            .environmentObject(env.discover)
            .environmentObject(env.sleepTimer)
    }
}
