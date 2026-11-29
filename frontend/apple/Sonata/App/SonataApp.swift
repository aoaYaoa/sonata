import SwiftUI

@main
struct SonataApp: App {
    @StateObject private var environment = AppEnvironment.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .sonataEnvironment(environment)
                #if os(macOS)
                .frame(minWidth: 720, minHeight: 480)
                #endif
                .preferredColorScheme(environment.settings.colorSchemeOverride)
        }
        #if os(macOS)
        .commands {
            PlaybackCommands(store: environment.playback)
        }
        #endif
    }
}
