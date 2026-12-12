import SwiftUI

@main
struct AudioVueApp: App {
    @State private var system = SonosSystem()
    @State private var account = SonosAccount()
    @State private var sources = SavedSources()
    @State private var volumePresets = VolumePresets()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(system)
                .environment(account)
                .environment(sources)
                .environment(volumePresets)
                .task { system.start() }
        }
    }
}
